import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// Firebase client settings are supplied at build time so no project-specific
/// Firebase file or private service-account key is committed to the repository.
abstract final class BenFirebaseOptions {
  static const _apiKey = String.fromEnvironment('BEN_FIREBASE_API_KEY');
  static const _projectId = String.fromEnvironment('BEN_FIREBASE_PROJECT_ID');
  static const _senderId =
      String.fromEnvironment('BEN_FIREBASE_MESSAGING_SENDER_ID');
  static const _androidAppId =
      String.fromEnvironment('BEN_FIREBASE_ANDROID_APP_ID');
  static const _iosAppId =
      String.fromEnvironment('BEN_FIREBASE_IOS_APP_ID');
  static const _iosBundleId =
      String.fromEnvironment('BEN_FIREBASE_IOS_BUNDLE_ID');

  static FirebaseOptions? get current {
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
    if (!isAndroid && !isIOS) return null;

    final appId = isAndroid ? _androidAppId.trim() : _iosAppId.trim();
    if (_apiKey.trim().isEmpty ||
        _projectId.trim().isEmpty ||
        _senderId.trim().isEmpty ||
        appId.isEmpty ||
        (isIOS && _iosBundleId.trim().isEmpty)) {
      return null;
    }

    return FirebaseOptions(
      apiKey: _apiKey.trim(),
      appId: appId,
      messagingSenderId: _senderId.trim(),
      projectId: _projectId.trim(),
      iosBundleId: isIOS ? _iosBundleId.trim() : null,
    );
  }
}
