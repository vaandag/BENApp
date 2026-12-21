import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/trust/data/api_trust_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {

  test('Trust privacy settings read and update search visibility', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET') {
        expect(request.url.path, '/api/privacy/settings');
        return http.Response(
          jsonEncode({'searchable': false}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      expect(request.method, 'POST');
      expect(request.url.path, '/api/privacy/settings');
      expect(jsonDecode(request.body), {'searchable': true});
      return http.Response(
        jsonEncode({'ok': true, 'searchable': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiTrustRepository(api);
      final settings = await repository.getPrivacySettings();
      expect(settings['searchable'], isFalse);
      await repository.updatePrivacySettings(searchable: true);
      expect(requests.map((r) => '${r.method} ${r.url.path}').toList(), [
        'GET /api/privacy/settings',
        'POST /api/privacy/settings',
      ]);
    } finally {
      await api.close();
    }
  });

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


  test('submitReport accepts BEN World event and event-chat target identifiers', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{}', 200, headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiTrustRepository(api);
      await repository.submitReport(targetType: 'world_event', targetId: 41, reason: 'harassment');
      await repository.submitReport(
        targetType: 'world_event_chat_message',
        targetId: 82,
        reason: 'spam',
        details: 'Problemli mesaj',
      );
      expect(requests, hasLength(2));
      expect(jsonDecode(requests[0].body), {
        'target_type': 'world_event','target_id': 41,'reason': 'harassment','details': '',
      });
      expect(jsonDecode(requests[1].body), {
        'target_type': 'world_event_chat_message','target_id': 82,
        'reason': 'spam','details': 'Problemli mesaj',
      });
    } finally {
      await api.close();
    }
  });

  test('admin moderation lists, resolves and searches reports through Trust', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.url.path == '/api/admin/reports') {
        expect(request.method, 'GET');
        expect(request.url.queryParameters['status'], 'open');
        return http.Response(
          jsonEncode([{'id': 19, 'target_type': 'memory', 'status': 'open'}]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/admin/users') {
        expect(request.method, 'GET');
        expect(request.url.queryParameters['q'], 'ada');
        return http.Response(
          jsonEncode([{'id': 4, 'username': 'ada'}]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      expect(request.method, 'POST');
      expect(request.url.path, '/api/admin/reports/19/resolve');
      expect(jsonDecode(request.body), {'status': 'resolved'});
      return http.Response(
        jsonEncode({'ok': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiTrustRepository(api);
      final reports = await repository.listReports();
      expect(reports.single['id'], 19);
      await repository.resolveReport(reportId: 19, status: 'resolved');
      final users = await repository.searchAdminUsers('ada');
      expect(users.single['username'], 'ada');
      expect(requests, hasLength(3));
    } finally {
      await api.close();
    }
  });


  test('admin media moderation lists and resolves quarantined uploads', () async {
    final requests = <http.Request>[];
    final api = ApiClient(
      client: MockClient((request) async {
        requests.add(request);
        if (request.method == 'GET') {
          expect(request.url.path, '/api/admin/media-moderation');
          expect(request.url.queryParameters['status'], 'review');
          return http.Response(
            jsonEncode([
              {
                'filename': 'u_7_pending.webp',
                'status': 'review',
                'mime': 'image/webp',
              }
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        expect(request.method, 'POST');
        expect(request.url.path, '/api/admin/media-moderation/u_7_pending.webp/resolve');
        expect(jsonDecode(request.body), {'status': 'approved'});
        return http.Response(
          jsonEncode({'ok': true, 'status': 'approved'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );
    await api.setToken('admin-media-token');
    try {
      final repository = ApiTrustRepository(api);
      final rows = await repository.listMediaModeration();
      expect(rows.single['filename'], 'u_7_pending.webp');
      final preview = repository.resolveMediaModerationPreview('u_7_pending.webp');
      expect(
        preview.uri,
        Uri.parse('https://api.example.test/api/admin/media-moderation/u_7_pending.webp/preview'),
      );
      expect(preview.headers['Authorization'], 'Bearer admin-media-token');
      await repository.resolveMediaModeration(
        filename: 'u_7_pending.webp',
        status: 'approved',
      );
      expect(requests, hasLength(2));
    } finally {
      await api.setToken(null);
      await api.close();
    }
  });

  test('Trust admin methods reject invalid moderation inputs before network', () async {
    var calls = 0;
    final api = ApiClient(
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      final repository = ApiTrustRepository(api);
      await expectLater(
        repository.listReports(status: 'unknown'),
        throwsArgumentError,
      );
      await expectLater(
        repository.resolveReport(reportId: 0, status: 'resolved'),
        throwsArgumentError,
      );
      expect(await repository.searchAdminUsers('a'), isEmpty);
      await expectLater(
        repository.listMediaModeration(status: 'unknown'),
        throwsArgumentError,
      );
      await expectLater(
        repository.resolveMediaModeration(
          filename: '../unsafe.webp',
          status: 'approved',
        ),
        throwsArgumentError,
      );
      expect(
        () => repository.resolveMediaModerationPreview('../unsafe.webp'),
        throwsArgumentError,
      );
      expect(calls, 0);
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
