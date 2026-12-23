import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/network/api_client.dart';
import 'auth_service.dart';

/// Optional remote-push integration. The BEN app remains usable when a
/// Firebase project has not yet been configured for this build.
final class PushNotificationService {
  PushNotificationService(this._api);

  static const _deviceIdKey = 'ben_push_installation_device_id';

  final ApiClient _api;
  final ValueNotifier<int?> openedNotificationId = ValueNotifier<int?>(null);

  FirebaseMessaging? _messaging;
  StreamSubscription<String>? _tokenSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  bool _initialized = false;
  bool _notificationsAllowed = false;
  String? _pendingToken;
  String? _lastUploadedToken;
  int? _lastUploadedUserId;

  Future<bool> initialize() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return false;
    if (_initialized) return true;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      final messaging = FirebaseMessaging.instance;
      _messaging = messaging;

      // FCM registration tokens, not Firebase Installation IDs, are valid
      // targets for the FCM HTTP v1 send API.
      _tokenSubscription ??= messaging.onTokenRefresh.listen(
        _onTokenRefreshed,
        onError: (_) {},
      );
      _openedSubscription ??= FirebaseMessaging.onMessageOpenedApp.listen(
        _onMessageOpened,
        onError: (_) {},
      );
      _foregroundSubscription ??= FirebaseMessaging.onMessage.listen(
        (_) {},
        onError: (_) {},
      );

      if (Platform.isIOS) {
        await messaging.setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );
      }

      _initialized = true;
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) _onMessageOpened(initialMessage);
      return true;
    } catch (_) {
      // Missing Firebase native configuration must never block app startup.
      _messaging = null;
      _initialized = false;
      return false;
    }
  }

  Future<void> registerForAuthenticatedUser() async {
    final messaging = _messaging;
    if (!_initialized || messaging == null || _api.currentToken == null) return;

    try {
      var settings = await messaging.getNotificationSettings();
      if (settings.authorizationStatus == AuthorizationStatus.notDetermined) {
        settings = await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
          provisional: false,
        );
      }

      final authorization = settings.authorizationStatus;
      _notificationsAllowed = authorization == AuthorizationStatus.authorized ||
          authorization == AuthorizationStatus.provisional;
      if (!_notificationsAllowed) return;

      // Apple requires the APNs token to exist before making FCM registration
      // API requests. It can arrive after permission has been granted.
      if (Platform.isIOS) {
        var apnsToken = await messaging.getAPNSToken();
        for (var attempt = 0; apnsToken == null && attempt < 20; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          apnsToken = await messaging.getAPNSToken();
        }
        if (apnsToken == null) return;
      }

      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        _pendingToken = token;
        await _uploadToken(token);
      }
    } catch (_) {
      // Push is optional and must not interrupt login, restore, or app resume.
    }
  }

  void _onTokenRefreshed(String token) {
    final normalized = token.trim();
    if (normalized.isEmpty) return;
    _pendingToken = normalized;
    if (_notificationsAllowed) unawaited(_uploadToken(normalized));
  }

  Future<void> _uploadToken(String token) async {
    final userId = AuthService.currentUser?.id;
    if (!_notificationsAllowed ||
        _api.currentToken == null ||
        userId == null ||
        userId <= 0 ||
        token.trim().isEmpty ||
        (_lastUploadedToken == token && _lastUploadedUserId == userId)) {
      return;
    }

    try {
      final deviceId = await _deviceId();
      await _api.post(
        'notifications/devices/register',
        body: {
          'device_id': deviceId,
          'platform': Platform.isIOS ? 'ios' : 'android',
          'label': Platform.isIOS ? 'iPhone' : 'Android',
          'push_provider': 'fcm',
          'push_token': token,
          'push_token_type': 'fcm_token',
        },
      );
      _lastUploadedToken = token;
      _lastUploadedUserId = userId;
    } catch (_) {
      // Do not cache failed uploads; the next registration callback/resume retries.
    }
  }

  Future<void> unregisterForSignedOutUser() async {
    if (!_initialized || _api.currentToken == null) return;
    try {
      await _api.post(
        'notifications/devices/unregister',
        body: {'device_id': await _deviceId()},
      );
    } catch (_) {
      // A failed remote unregister must not prevent the local logout.
    } finally {
      _lastUploadedToken = null;
      _lastUploadedUserId = null;
    }
  }

  Future<String> _deviceId() async {
    final preferences = await SharedPreferences.getInstance();
    final existing = preferences.getString(_deviceIdKey)?.trim();
    if (existing != null &&
        RegExp(r'^ben-fcm-[a-f0-9]{32}$').hasMatch(existing)) {
      return existing;
    }

    final random = Random.secure();
    final suffix = List<String>.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      growable: false,
    ).join();
    final value = 'ben-fcm-$suffix';
    await preferences.setString(_deviceIdKey, value);
    return value;
  }

  void _onMessageOpened(RemoteMessage message) {
    final id = int.tryParse('${message.data['notification_id'] ?? ''}');
    if (id != null && id > 0) openedNotificationId.value = id;
  }

  Future<void> dispose() async {
    await _tokenSubscription?.cancel();
    await _openedSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    openedNotificationId.dispose();
  }
}
