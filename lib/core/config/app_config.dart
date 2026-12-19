import 'package:flutter/foundation.dart';

/// API address can be overridden at build time with BEN_API_URL.
/// Every client build must receive the API root (ending in /api), not only
/// the host root; otherwise every relative endpoint path would resolve to a
/// different URL and appear as an endpoint-not-found response.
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
      final uri = Uri.tryParse(value);
      if (uri == null ||
          !uri.hasAuthority ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment ||
          !uri.path.endsWith('/api') ||
          !['http', 'https'].contains(uri.scheme.toLowerCase())) {
        return '';
      }

      if (debugMode) return value;

      if (uri.scheme.toLowerCase() != 'https' ||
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
