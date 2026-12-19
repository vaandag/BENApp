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

    test('debug builds may use an explicit local HTTP API root', () {
      expect(
        AppConfig.resolveApiBaseUrl(
          debugMode: true,
          targetPlatform: TargetPlatform.iOS,
          configured: 'http://192.168.1.24:8080/api/',
        ),
        'http://192.168.1.24:8080/api',
      );
    });

    test('debug builds reject a host root that omits the /api prefix', () {
      expect(
        AppConfig.resolveApiBaseUrl(
          debugMode: true,
          targetPlatform: TargetPlatform.iOS,
          configured: 'http://192.168.1.24:8080',
        ),
        isEmpty,
      );
    });

    test('release builds accept a public HTTPS API root and normalize trailing slash', () {
      expect(
        AppConfig.resolveApiBaseUrl(
          debugMode: false,
          targetPlatform: TargetPlatform.iOS,
          configured: 'https://api.ben.example/api/',
        ),
        'https://api.ben.example/api',
      );
    });

    test('release builds reject missing, HTTP, local or non-API addresses', () {
      for (final value in [
        '',
        'http://api.ben.example/api',
        'https://localhost/api',
        'https://ben.local/api',
        'https://api.ben.example',
        'https://api.ben.example/v1',
        'https://user:pass@api.ben.example/api',
        'https://api.ben.example/api?x=1',
        'https://api.ben.example/api#fragment',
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

    test('debug builds also reject query and fragment in the API root', () {
      for (final value in [
        'http://192.168.1.24:8080/api?x=1',
        'http://192.168.1.24:8080/api#fragment',
        'ftp://192.168.1.24:8080/api',
        'http://192.168.1.24:8080/API',
      ]) {
        expect(
          AppConfig.resolveApiBaseUrl(
            debugMode: true,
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
