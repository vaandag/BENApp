import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/network/api_client.dart';

/// Optional remote-push integration. The BEN app remains usable when a
/// Firebase project has not yet been configured for this build.
final class PushNotificationService {
  PushNotificationService(this._api);

  static const _deviceIdKey = 'ben_push_installation_device_id';

  final ApiClient _api;
  final ValueNotifier<int?> openedNotificationId = ValueNotifier<int?>(null);

  FirebaseMessaging? _messaging;
  StreamSubscription<String>? _fidSubscription;
  StreamSubscription<RemoteMessage>? _openedSubscription;
  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  bool _initialized = false;
  bool _notificationsAllowed = false;
  String? _pendingFid;
  String? _lastUploadedFid;

  Future<bool> initialize() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return false;
    if (_initialized) return true;

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      final messaging = FirebaseMessaging.instance;
      _messaging = messaging;

      // Subscribe before register(): a successful registration is delivered
      // asynchronously through onRegistered rather than returned by register().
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

      // onRegistered emits the FID; never use the deprecated getToken API.
      await messaging.register();
      final pendingFid = _pendingFid;
      if (pendingFid != null) {
        await _uploadFid(pendingFid);
      }
    } catch (_) {
      // Push is optional and must not interrupt login, restore, or app resume.
    }
  }

  void _onFidRegistered(String fid) {
    final normalized = fid.trim();
    if (normalized.isEmpty) return;
    _pendingFid = normalized;
    if (_notificationsAllowed) unawaited(_uploadFid(normalized));
  }

  Future<void> _uploadFid(String fid) async {
    if (!_notificationsAllowed ||
        _api.currentToken == null ||
        fid.trim().isEmpty ||
        _lastUploadedFid == fid) {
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
          'push_fid': fid,
        },
      );
      // Deduplicate repeated startup/manual callbacks only for this process.
      // The FID is uploaded again on the next app start so the server can
      // refresh its last-seen state even if its previous record was removed.
      _lastUploadedFid = fid;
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
