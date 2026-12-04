import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/trust/data/api_trust_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('listBlockedUsers maps the existing blocks endpoint', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/blocks');
      return http.Response(
        jsonEncode([{'id': 12, 'username': 'blocked_user'}]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final rows = await ApiTrustRepository(api).listBlockedUsers();
      expect(rows.single['username'], 'blocked_user');
    } finally {
      await api.close();
    }
  });

  test('block and unblock preserve existing endpoint paths', () async {
    var calls = 0;
    final client = MockClient((request) async {
      expect(request.url.path, '/api/users/12/block');
      expect(request.method, calls++ == 0 ? 'POST' : 'DELETE');
      return http.Response('{}', 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiTrustRepository(api);
      await repository.blockUser(12);
      await repository.unblockUser(12);
    } finally {
      await api.close();
    }
  });

  test('submitReport preserves report payload keys', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/reports');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['target_type'], 'user');
      expect(body['target_id'], 12);
      expect(body['reason'], 'spam');
      expect(body['details'], 'test');
      return http.Response('{}', 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      await ApiTrustRepository(api).submitReport(
        targetType: 'user',
        targetId: 12,
        reason: 'spam',
        details: 'test',
      );
    } finally {
      await api.close();
    }
  });

  test('admin status fails closed', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/admin/status');
      return http.Response('server error', 500);
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      expect(await ApiTrustRepository(api).isCurrentUserAdmin(), isFalse);
    } finally {
      await api.close();
    }
  });
}
