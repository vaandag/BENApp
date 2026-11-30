import 'package:flutter/foundation.dart';

/// API address can be overridden at build time with BEN_API_URL.
/// Release builds only accept an explicit HTTPS API endpoint. Local HTTP
/// defaults remain available for debug builds and emulator development.
class AppConfig {
  static const String _configuredApiUrl =
      String.fromEnvironment('BEN_API_URL');

  static String resolveApiBaseUrl({
    required bool debugMode,
    required TargetPlatform targetPlatform,
    required String configured,
  }) {
    final value = configured.trim().replaceFirst(RegExp(r'/+$'), '');
    if (value.isNotEmpty) {
      if (debugMode) return value;
      final uri = Uri.tryParse(value);
      if (uri == null ||
          uri.scheme.toLowerCase() != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.host.toLowerCase() == 'localhost' ||
          uri.host.toLowerCase().endsWith('.local')) {
        return '';
      }
      return value;
    }

    if (!debugMode) return '';
    return targetPlatform == TargetPlatform.android
        ? 'http://10.0.2.2:8080/api'
        : 'http://127.0.0.1:8080/api';
  }

  static final String apiBaseUrl = resolveApiBaseUrl(
    debugMode: kDebugMode,
    targetPlatform: defaultTargetPlatform,
    configured: _configuredApiUrl,
  );
}
