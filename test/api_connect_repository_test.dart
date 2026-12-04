import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/messages/data/api_connect_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('Connect adapter preserves conversation and notification endpoints', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      if (request.method == 'GET') {
        return http.Response(
          jsonEncode({'count': 2}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response('{}', 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiConnectRepository(api);
      final result = await repository.get(
        'notifications/unread-count',
        query: {'user_id': '4'},
      );
      expect(result['count'], 2);
      await repository.post('notifications/18/read');
      await repository.delete('notifications/19');

      expect(calls, [
        'GET /api/notifications/unread-count',
        'POST /api/notifications/18/read',
        'DELETE /api/notifications/19',
      ]);
    } finally {
      await api.close();
    }
  });
}
