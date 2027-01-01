import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config/ben_firebase_options.dart';
import '../core/network/api_client.dart';

const String benNotificationChannelId = 'ben_notifications';

@pragma('vm:entry-point')
Future<void> benFirebaseMessagingBackgroundHandler(RemoteMessage message) async {
  final options = BenFirebaseOptions.current;
  if (options != null && Firebase.apps.isEmpty) {
    await Firebase.initializeApp(options: options);
  }
}

/// Bridges FCM/APNs delivery to BEN's authenticated device registry.
///
/// The service is intentionally inert until the app is built with the public
/// Firebase client options for the correct Android/iOS application.
final class PushNotificationService {
  PushNotificationService({required ApiClient api}) : _api = api;

  static const String _deviceIdKey = 'ben_push_device_id';

  final ApiClient _api;
  FirebaseMessaging? _messagingInstance;
  FirebaseMessaging get _messaging =>
      _messagingInstance ??= FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;

  void Function(Map<String, dynamic> notification)? _onOpened;
  VoidCallback? _onReceived;
  String? _deviceId;
  bool _initialized = false;
  bool _enabled = false;

  bool get isEnabled => _enabled;

  Future<void> initialize({
    required void Function(Map<String, dynamic> notification) onOpened,
    required VoidCallback onReceived,
  }) async {
    if (_initialized) return;
    _initialized = true;
    _onOpened = onOpened;
    _onReceived = onReceived;

    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    final options = BenFirebaseOptions.current;
    if (options == null) {
      debugPrint('BEN push is waiting for Firebase client build settings.');
      return;
    }

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: options);
      }
      FirebaseMessaging.onBackgroundMessage(
        benFirebaseMessagingBackgroundHandler,
      );

      if (Platform.isAndroid) {
        await _createAndroidChannel();
      }
      await _initializeLocalNotifications();

      await _messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      _foregroundSubscription = FirebaseMessaging.onMessage.listen(
        _handleForegroundMessage,
        onError: (Object error) {
          debugPrint('BEN push foreground stream error: ${error.runtimeType}');
        },
      );
      _openedSubscription =
          FirebaseMessaging.onMessageOpenedApp.listen(_handleOpenedMessage);

      final permission = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      final allowed =
          permission.authorizationStatus == AuthorizationStatus.authorized ||
          permission.authorizationStatus == AuthorizationStatus.provisional;
      if (!allowed) {
        debugPrint('BEN push permission was not granted on this device.');
        return;
      }

      // Install the refresh listener before APNs readiness checks so a token
      // created slightly later can still be registered without relaunching BEN.
      _deviceId = await _getOrCreateDeviceId();
      _tokenRefreshSubscription = _messaging.onTokenRefresh.listen(
        (token) => unawaited(_registerToken(token)),
        onError: (Object error) {
          debugPrint('BEN push token refresh failed: ${error.runtimeType}');
        },
      );

      if (Platform.isIOS) {
        // APNs registration can complete after Firebase Messaging is ready.
        // Wait briefly rather than requesting an FCM token too early.
        String? apnsToken;
        for (var attempt = 0; attempt < 10; attempt++) {
          apnsToken = await _messaging.getAPNSToken();
          if (apnsToken != null && apnsToken.isNotEmpty) break;
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
        if (apnsToken == null || apnsToken.isEmpty) {
          debugPrint('BEN push is waiting for the iOS APNs registration.');
          return;
        }
      }

      final token = await _messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _registerToken(token);
      }

      final initialMessage = await _messaging.getInitialMessage();
      if (initialMessage != null) {
        _openNotification(initialMessage.data);
      }

      final localLaunch =
          await _localNotifications.getNotificationAppLaunchDetails();
      final localPayload = localLaunch?.notificationResponse?.payload;
      if (localLaunch?.didNotificationLaunchApp == true &&
          localPayload != null &&
          localPayload.isNotEmpty) {
        _openPayload(localPayload);
      }
    } catch (error) {
      debugPrint('BEN push initialization failed: ${error.runtimeType}');
    }
  }

  Future<void> _createAndroidChannel() async {
    const channel = AndroidNotificationChannel(
      benNotificationChannelId,
      'BEN bildirimleri',
      description: 'BEN hesabındaki mesajlar, anılar ve sosyal etkinlikler.',
      importance: Importance.max,
      playSound: true,
    );
    final android = _localNotifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(channel);
  }

  Future<void> _initializeLocalNotifications() async {
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('ben_notification_icon'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    await _localNotifications.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) _openPayload(payload);
      },
    );
  }

  Future<String> _getOrCreateDeviceId() async {
    final preferences = await SharedPreferences.getInstance();
    final existing = preferences.getString(_deviceIdKey);
    if (existing != null &&
        RegExp(r'^[A-Za-z0-9._:-]{12,128}$').hasMatch(existing)) {
      return existing;
    }

    final random = Random.secure();
    final bytes = List<int>.generate(24, (_) => random.nextInt(256));
    final identifier = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    await preferences.setString(_deviceIdKey, identifier);
    return identifier;
  }

  Future<void> _registerToken(String token) async {
    final deviceId = _deviceId ??= await _getOrCreateDeviceId();
    try {
      await _api.post(
        'notifications/devices/register',
        body: {
          'device_id': deviceId,
          'platform': Platform.isIOS ? 'ios' : 'android',
          'label': Platform.isIOS ? 'iPhone / iPad' : 'Android device',
          'push_token': token,
        },
      );
      _enabled = true;
    } catch (error) {
      debugPrint('BEN push device registration failed: ${error.runtimeType}');
    }
  }

  Future<void> refreshRegistration() async {
    if (!_initialized || Firebase.apps.isEmpty || _deviceId == null) return;
    try {
      final token = await _messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _registerToken(token);
      }
    } catch (error) {
      debugPrint('BEN push registration refresh failed: ${error.runtimeType}');
    }
  }

  Future<void> unregisterDevice() async {
    final deviceId = _deviceId;
    if (deviceId == null || !_enabled) return;
    try {
      await _api.post(
        'notifications/devices/unregister',
        body: {'device_id': deviceId},
      );
    } catch (error) {
      debugPrint('BEN push device unregistration failed: ${error.runtimeType}');
    } finally {
      _enabled = false;
    }
  }

  void _handleForegroundMessage(RemoteMessage message) {
    _onReceived?.call();
    if (Platform.isAndroid) {
      unawaited(_showAndroidNotification(message));
    }
  }

  Future<void> _showAndroidNotification(RemoteMessage message) async {
    final title = message.notification?.title ?? 'BEN';
    final dataText = message.data['text']?.toString().trim() ?? '';
    final body = message.notification?.body ??
        (dataText.isNotEmpty ? dataText : 'Yeni bir bildirimin var.');
    final encodedPayload = jsonEncode(
      message.data.map((key, value) => MapEntry(key, value.toString())),
    );
    final rawId = message.messageId?.hashCode ??
        DateTime.now().millisecondsSinceEpoch;
    final id = rawId == -0x80000000 ? 0 : rawId.abs();

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        benNotificationChannelId,
        'BEN bildirimleri',
        channelDescription:
            'BEN hesabındaki mesajlar, anılar ve sosyal etkinlikler.',
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
      ),
    );
    await _localNotifications.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
      payload: encodedPayload,
    );
  }

  void _handleOpenedMessage(RemoteMessage message) {
    _openNotification(message.data);
  }

  void _openPayload(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        _openNotification(
          decoded.map((key, value) => MapEntry(key.toString(), value)),
        );
      }
    } catch (_) {
      // Ignore malformed notification payloads; never guess a destination.
    }
  }

  void _openNotification(Map<dynamic, dynamic> data) {
    if (data.isEmpty) return;
    final notification = data.map(
      (key, value) => MapEntry(key.toString(), value),
    );
    _onOpened?.call(notification);
  }

  Future<void> dispose() async {
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();
    await _tokenRefreshSubscription?.cancel();
    _foregroundSubscription = null;
    _openedSubscription = null;
    _tokenRefreshSubscription = null;
    _onOpened = null;
    _onReceived = null;
  }
}
