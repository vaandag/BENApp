import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/social/data/api_social_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('clan discovery and membership use the documented API routes', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      if (request.url.path == '/api/clans' && request.method == 'GET') {
        expect(request.url.queryParameters, {'q': 'foto', 'scope': 'all'});
        return http.Response(
          jsonEncode([
            {'id': 3, 'name': 'Fotoğrafçılar', 'member_count': 12},
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans' && request.method == 'POST') {
        expect(jsonDecode(request.body), {
          'name': 'Fotoğrafçılar',
          'description': 'Şehirde görsel keşif',
          'category': 'Fotoğraf',
          'join_policy': 'approval',
        });
        return http.Response(
          jsonEncode({
            'ok': true,
            'clan': {'id': 3, 'name': 'Fotoğrafçılar'},
          }),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3' && request.method == 'GET') {
        return http.Response(
          jsonEncode({
            'clan': {
              'id': 3,
              'name': 'Fotoğrafçılar',
              'members': [],
              'membership_status': 'pending',
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/join') {
        return http.Response(
          jsonEncode({'ok': true, 'status': 'pending'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/leave') {
        return http.Response(
          jsonEncode({'ok': true, 'left': true}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/close') {
        return http.Response(
          jsonEncode({'ok': true, 'closed': true}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/messages' &&
          request.method == 'GET') {
        return http.Response(
          jsonEncode([
            {'id': 7, 'body': 'Merhaba klan'},
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/messages' &&
          request.method == 'POST') {
        expect(jsonDecode(request.body), {'body': 'Merhaba klan'});
        return http.Response(
          jsonEncode({'ok': true, 'id': 8}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/requests' &&
          request.method == 'GET') {
        return http.Response(
          jsonEncode([
            {'user_id': 14, 'username': 'ada'},
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/requests/14') {
        expect(jsonDecode(request.body), {'decision': 'approve'});
        return http.Response(
          jsonEncode({'ok': true, 'approved': true}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/members/14/role') {
        expect(jsonDecode(request.body), {'role': 'admin'});
        return http.Response(
          jsonEncode({'ok': true, 'role': 'admin'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/members/14/remove') {
        return http.Response(
          jsonEncode({'ok': true, 'removed': true}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response(
        jsonEncode({'ok': false, 'message': 'Unexpected request'}),
        404,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final api = ApiClient(
      client: client,
      baseUrl: 'https://api.example.test/api',
    );
    try {
      final repository = ApiSocialRepository(api);
      final clans = await repository.listClans(query: 'foto');
      expect(clans.single['name'], 'Fotoğrafçılar');

      final created = await repository.createClan(
        name: ' Fotoğrafçılar ',
        description: 'Şehirde görsel keşif',
        category: 'Fotoğraf',
        joinPolicy: 'approval',
      );
      expect(created['id'], 3);

      final clan = await repository.getClan(3);
      expect(clan['membership_status'], 'pending');
      expect((await repository.joinClan(3))['status'], 'pending');
      await repository.leaveClan(3);
      await repository.closeClan(3);

      final messages = await repository.listClanMessages(3);
      expect(messages.single['id'], 7);
      expect(
        await repository.sendClanMessage(
          clanId: 3,
          body: ' Merhaba klan ',
        ),
        8,
      );

      final requests = await repository.listClanRequests(3);
      expect(requests.single['user_id'], 14);
      await repository.reviewClanRequest(
        clanId: 3,
        userId: 14,
        decision: 'approve',
      );
      await repository.setClanMemberRole(
        clanId: 3,
        userId: 14,
        role: 'admin',
      );
      await repository.removeClanMember(clanId: 3, userId: 14);

      expect(calls, [
        'GET /api/clans',
        'POST /api/clans',
        'GET /api/clans/3',
        'POST /api/clans/3/join',
        'POST /api/clans/3/leave',
        'POST /api/clans/3/close',
        'GET /api/clans/3/messages',
        'POST /api/clans/3/messages',
        'GET /api/clans/3/requests',
        'POST /api/clans/3/requests/14',
        'POST /api/clans/3/members/14/role',
        'POST /api/clans/3/members/14/remove',
      ]);
    } finally {
      await api.close();
    }
  });

  test('clan messages reject blank or oversized input before the request', () async {
    final client = MockClient((request) async {
      fail('Invalid clan messages must not be sent.');
    });
    final api = ApiClient(
      client: client,
      baseUrl: 'https://api.example.test/api',
    );
    try {
      final repository = ApiSocialRepository(api);
      await expectLater(
        repository.sendClanMessage(clanId: 3, body: '   '),
        throwsArgumentError,
      );
      await expectLater(
        repository.sendClanMessage(clanId: 3, body: List<String>.filled(1001, 'x').join()),
        throwsArgumentError,
      );
    } finally {
      await api.close();
    }
  });
}
