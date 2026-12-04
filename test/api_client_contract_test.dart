import 'dart:convert';

import 'package:benapp/core/errors/app_exception.dart';
import 'package:benapp/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('server errors preserve backend code and response request ID', () async {
    final api = ApiClient(
      client: MockClient((request) async {
        expect(request.headers['X-Request-Id'], isNotEmpty);
        return http.Response(
          jsonEncode({
            'ok': false,
            'message': 'Sunucu geçici olarak kullanılamıyor.',
            'code': 'SERVICE_UNAVAILABLE',
          }),
          503,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'x-request-id': 'ben-request-503',
          },
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      await expectLater(
        api.get('health'),
        throwsA(
          isA<ServerException>()
              .having((error) => error.statusCode, 'statusCode', 503)
              .having((error) => error.code, 'code', 'SERVICE_UNAVAILABLE')
              .having((error) => error.requestId, 'requestId', 'ben-request-503'),
        ),
      );
    } finally {
      await api.close();
    }
  });

  test('client errors retain server code and sent request ID fallback', () async {
    String? sentRequestId;
    final api = ApiClient(
      client: MockClient((request) async {
        sentRequestId = request.headers['X-Request-Id'];
        return http.Response(
          jsonEncode({
            'ok': false,
            'message': 'Anı bulunamadı.',
            'code': 'MEMORY_NOT_FOUND',
          }),
          404,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      await expectLater(
        api.get('memories/404'),
        throwsA(
          isA<ApiException>()
              .having((error) => error.statusCode, 'statusCode', 404)
              .having((error) => error.code, 'code', 'MEMORY_NOT_FOUND')
              .having((error) => error.requestId, 'requestId', isNotEmpty),
        ),
      );
      expect(sentRequestId, isNotEmpty);
    } finally {
      await api.close();
    }
  });

  test('unauthorized errors preserve authorization code and correlation ID', () async {
    final api = ApiClient(
      client: MockClient((_) async => http.Response(
        jsonEncode({
          'ok': false,
          'message': 'Oturum süresi doldu.',
          'code': 'AUTH_REQUIRED',
        }),
        401,
        headers: {
          'content-type': 'application/json; charset=utf-8',
          'x-request-id': 'ben-auth-401',
        },
      )),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      await expectLater(
        api.get('identity/me'),
        throwsA(
          isA<UnauthorizedException>()
              .having((error) => error.code, 'code', 'AUTH_REQUIRED')
              .having((error) => error.requestId, 'requestId', 'ben-auth-401'),
        ),
      );
    } finally {
      await api.close();
    }
  });

  test('retry-safe reads get a fresh request ID for each attempt', () async {
    final requestIds = <String>[];
    var attempt = 0;
    final api = ApiClient(
      client: MockClient((request) async {
        requestIds.add(request.headers['X-Request-Id'] ?? '');
        attempt++;
        if (attempt == 1) {
          return http.Response(
            jsonEncode({'ok': false, 'message': 'Tekrar dene.', 'code': 'TEMPORARY'}),
            503,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response(
          jsonEncode({'ok': true}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      final result = await api.get('health');
      expect(result['ok'], isTrue);
      expect(requestIds, hasLength(2));
      expect(requestIds.every((id) => id.isNotEmpty), isTrue);
      expect(requestIds.toSet(), hasLength(2));
    } finally {
      await api.close();
    }
  });
}
