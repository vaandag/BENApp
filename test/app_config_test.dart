import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:benapp/core/config/app_config.dart';

void main() {
  group('AppConfig.resolveApiBaseUrl', () {
    test('debug builds keep platform-specific local defaults', () {
      expect(
        AppConfig.resolveApiBaseUrl(
          debugMode: true,
          targetPlatform: TargetPlatform.android,
          configured: '',
        ),
        'http://10.0.2.2:8080/api',
      );
      expect(
        AppConfig.resolveApiBaseUrl(
          debugMode: true,
          targetPlatform: TargetPlatform.iOS,
          configured: '',
        ),
        'http://127.0.0.1:8080/api',
      );
    });

    test('debug builds may use an explicit local HTTP API', () {
      expect(
        AppConfig.resolveApiBaseUrl(
          debugMode: true,
          targetPlatform: TargetPlatform.iOS,
          configured: 'http://192.168.1.24:8080/api/',
        ),
        'http://192.168.1.24:8080/api',
      );
    });

    test('release builds accept a public HTTPS API and normalize trailing slash', () {
      expect(
        AppConfig.resolveApiBaseUrl(
          debugMode: false,
          targetPlatform: TargetPlatform.iOS,
          configured: 'https://api.ben.example/api/',
        ),
        'https://api.ben.example/api',
      );
    });

    test('release builds reject missing, HTTP and local API addresses', () {
      for (final value in [
        '',
        'http://api.ben.example/api',
        'https://localhost/api',
        'https://ben.local/api',
      ]) {
        expect(
          AppConfig.resolveApiBaseUrl(
            debugMode: false,
            targetPlatform: TargetPlatform.android,
            configured: value,
          ),
          isEmpty,
          reason: 'Should reject $value',
        );
      }
    });
  });
}
