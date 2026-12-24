import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/network/api_client.dart';
import 'auth_service.dart';

/// Optional Firebase push integration using Firebase Installation IDs.
/// The application remains usable when Firebase project files are not present.
final class PushNotificationService {
  PushNotificationService(this._api);

  static const _deviceIdKey = 'ben_push_installation_device_id';
  static const _fidValueKeyPrefix = 'ben_push_fid_value_';
  static const _fidUploadedAtKeyPrefix = 'ben_push_fid_uploaded_at_';
  static const _fidRefreshInterval = Duration(days: 7);

  final ApiClient _api;
  final ValueNotifier<int?> openedNotificationId = ValueNotifier<int?>(null);

  FirebaseMessaging? _messaging;
  StreamSubscription<String>? _fidSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;

  final Set<String> _uploadsInFlight = <String>{};
  bool _initialized = false;
  bool _notificationsAllowed = false;
  bool _signingOut = false;

  Future<bool> initialize() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return false;
    if (_initialized) return true;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }

      final messaging = FirebaseMessaging.instance;
      _messaging = messaging;

      // FIDs are delivered asynchronously. Subscribe before calling register().
      _fidSubscription ??= messaging.onRegistered.listen(
        _onFidRegistered,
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
      // Missing native Firebase files must never block sign-in or app startup.
      _messaging = null;
      _initialized = false;
      return false;
    }
  }

  Future<void> registerForAuthenticatedUser() async {
    _signingOut = false;
    final messaging = _messaging;
    final userId = AuthService.currentUser?.id;
    if (!_initialized ||
        messaging == null ||
        _api.currentToken == null ||
        userId == null ||
        userId <= 0) {
      return;
    }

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

      // Apple requires APNs registration to complete before FCM APIs are used.
      if (Platform.isIOS) {
        var apnsToken = await messaging.getAPNSToken();
        for (var attempt = 0; apnsToken == null && attempt < 20; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 300));
          apnsToken = await messaging.getAPNSToken();
        }
        if (apnsToken == null) return;
      }

      // The FID is delivered asynchronously by onRegistered. Each callback
      // refreshes the server-side last-seen timestamp, even for an existing FID.
      await messaging.register();
    } catch (_) {
      // Push is optional; notification failures must not interrupt the session.
    }
  }

  void _onFidRegistered(String fid) {
    final normalized = fid.trim();
    if (normalized.isEmpty) return;
    if (_notificationsAllowed) unawaited(_uploadFid(normalized));
  }

  Future<void> _uploadFid(String fid) async {
    final userId = AuthService.currentUser?.id;
    if (_signingOut ||
        !_notificationsAllowed ||
        _api.currentToken == null ||
        userId == null ||
        userId <= 0 ||
        fid.trim().isEmpty) {
      return;
    }

    final uploadKey = '$userId:$fid';
    if (!_uploadsInFlight.add(uploadKey)) return;

    try {
      final preferences = await SharedPreferences.getInstance();
      final fidValueKey = '$_fidValueKeyPrefix$userId';
      final fidUploadedAtKey = '$_fidUploadedAtKeyPrefix$userId';
      final lastFid = preferences.getString(fidValueKey);
      final lastUploadedAt = preferences.getInt(fidUploadedAtKey);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final recentlyUploaded = lastFid == fid &&
          lastUploadedAt != null &&
          now >= lastUploadedAt &&
          now - lastUploadedAt < _fidRefreshInterval.inMilliseconds;
      if (recentlyUploaded) return;

      final deviceId = await _deviceId();
      // Do not let a delayed FID callback cross a local account transition.
      if (_signingOut ||
          AuthService.currentUser?.id != userId ||
          _api.currentToken == null) {
        return;
      }

      await _api.post(
        'notifications/devices/register',
        body: {
          'device_id': deviceId,
          'platform': Platform.isIOS ? 'ios' : 'android',
          'label': Platform.isIOS ? 'iPhone' : 'Android',
          'push_provider': 'fcm',
          'push_fid': fid,
        },
      );

      // Keep the server-side FID active by refreshing it at least weekly.
      if (!_signingOut && AuthService.currentUser?.id == userId) {
        await preferences.setString(fidValueKey, fid);
        await preferences.setInt(fidUploadedAtKey, now);
      }
    } catch (_) {
      // Retry on the next registration callback or authenticated app resume.
    } finally {
      _uploadsInFlight.remove(uploadKey);
    }
  }

  Future<void> unregisterForSignedOutUser() async {
    _signingOut = true;
    final userId = AuthService.currentUser?.id;
    try {
      if (_initialized && _api.currentToken != null) {
        await _api.post(
          'notifications/devices/unregister',
          body: {'device_id': await _deviceId()},
        );
      }
    } catch (_) {
      // A failed remote unregister must not prevent local sign-out.
    } finally {
      // A later sign-in must re-register even when it uses the same FID.
      if (userId != null && userId > 0) {
        try {
          final preferences = await SharedPreferences.getInstance();
          await preferences.remove('$_fidValueKeyPrefix$userId');
          await preferences.remove('$_fidUploadedAtKeyPrefix$userId');
        } catch (_) {
          // Local sign-out must not depend on preferences availability.
        }
      }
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
    await _fidSubscription?.cancel();
    await _openedSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    openedNotificationId.dispose();
  }
}
