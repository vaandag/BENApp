import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/core/input/utf8_byte_limit_formatter.dart';
import 'package:benapp/features/messages/data/api_connect_repository.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('typed messaging methods preserve routes and payload ownership', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      dynamic body;
      switch ('${request.method} ${request.url.path}') {
        case 'GET /api/messages/conversations':
          body = [
            {'id': 7, 'username': 'ada', 'unread_count': 3},
          ];
          break;
        case 'GET /api/users/7':
          body = {'id': 7, 'username': 'ada'};
          break;
        case 'GET /api/users':
          body = [{'id': 7, 'username': 'ada'}];
          break;
        case 'GET /api/messages':
          body = [{'id': 21, 'sender_id': 7, 'body': 'Merhaba'}];
          break;
        case 'POST /api/messages':
          expect(jsonDecode(request.body), {
            'receiver_id': 7,
            'body': 'Merhaba BEN',
          });
          body = {'ok': true, 'id': 22};
          break;
        case 'POST /api/messages/read':
          expect(jsonDecode(request.body), {'with_user_id': 7});
          body = {'ok': true};
          break;
        case 'POST /api/messages/22/edit':
          expect(jsonDecode(request.body), {'body': 'Düzenlenmiş'});
          body = {'ok': true};
          break;
        case 'DELETE /api/messages/22':
          body = {'ok': true};
          break;
        default:
          body = {'ok': true};
      }
      return http.Response(
        jsonEncode(body),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiConnectRepository(api);
      final conversations = await repository.listConversations(userId: 4);
      expect(conversations.single['id'], 7);
      expect(conversations.single['unread_count'], 3);
      expect((await repository.getUser(7))['username'], 'ada');
      expect((await repository.searchUsers('ada')).single['id'], 7);
      expect((await repository.listMessages(7)).single['id'], 21);
      await repository.markConversationRead(7);
      expect(await repository.sendMessage(receiverId: 7, body: ' Merhaba BEN '), 22);
      await repository.editMessage(messageId: 22, body: ' Düzenlenmiş ');
      await repository.deleteMessage(22);

      expect(requests.map((r) => '${r.method} ${r.url.path}').toList(), [
        'GET /api/messages/conversations',
        'GET /api/users/7',
        'GET /api/users',
        'GET /api/messages',
        'POST /api/messages/read',
        'POST /api/messages',
        'POST /api/messages/22/edit',
        'DELETE /api/messages/22',
      ]);
      expect(requests[0].url.queryParameters['user_id'], '4');
      expect(requests[2].url.queryParameters['q'], 'ada');
      expect(requests[3].url.queryParameters['with_user_id'], '7');
      expect(requests[3].url.queryParameters['limit'], '50');
    } finally {
      await api.close();
    }
  });

  test('message history requests a bounded older page by cursor', () async {
    final api = ApiClient(
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/messages');
        expect(request.url.queryParameters, {
          'with_user_id': '7',
          'before_id': '21',
          'limit': '20',
        });
        return http.Response(
          jsonEncode([
            {'id': 18, 'sender_id': 7, 'body': 'Eski mesaj'},
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      final page = await ApiConnectRepository(api).listMessages(
        7,
        beforeId: 21,
        limit: 20,
      );
      expect(page.single['id'], 18);
    } finally {
      await api.close();
    }
  });

  test('typed messaging methods reject invalid user and message ids', () async {
    final api = ApiClient(
      client: MockClient((_) async => http.Response('{}', 200)),
      baseUrl: 'https://api.example.test/api',
    );
    final repository = ApiConnectRepository(api);
    try {
      await expectLater(repository.getUser(0), throwsArgumentError);
      await expectLater(repository.listMessages(-1), throwsArgumentError);
      await expectLater(repository.listMessages(7, beforeId: 0), throwsArgumentError);
      await expectLater(repository.listMessages(7, limit: 101), throwsArgumentError);
      await expectLater(repository.markConversationRead(0), throwsArgumentError);
      await expectLater(
        repository.sendMessage(receiverId: 0, body: 'Merhaba'),
        throwsArgumentError,
      );
      await expectLater(
        repository.editMessage(messageId: 1, body: ''),
        throwsArgumentError,
      );
      // PHP measures the 5000-character contract in UTF-8 bytes. Emoji use
      // multiple bytes, so Flutter must reject the same payload consistently.
      final tooManyBytes = List.filled(1251, '😀').join();
      await expectLater(
        repository.sendMessage(receiverId: 7, body: tooManyBytes),
        throwsArgumentError,
      );
      await expectLater(
        repository.editMessage(messageId: 1, body: tooManyBytes),
        throwsArgumentError,
      );
      await expectLater(repository.deleteMessage(0), throwsArgumentError);
    } finally {
      await api.close();
    }
  });

  test('UTF-8 byte limit formatter matches the direct-message API contract', () {
    const formatter = Utf8ByteLimitFormatter(8);
    const empty = TextEditingValue();

    const asciiAtLimit = TextEditingValue(text: '12345678');
    expect(formatter.formatEditUpdate(empty, asciiAtLimit), asciiAtLimit);

    // Four Turkish characters use eight UTF-8 bytes, even though the Dart
    // string contains only four characters.
    const turkishAtLimit = TextEditingValue(text: 'şşşş');
    expect(formatter.formatEditUpdate(empty, turkishAtLimit), turkishAtLimit);

    // Two emoji use exactly eight UTF-8 bytes and must remain valid.
    const emojiAtLimit = TextEditingValue(text: '😀😀');
    expect(formatter.formatEditUpdate(empty, emojiAtLimit), emojiAtLimit);

    // A valid existing draft is kept intact when the next edit exceeds the
    // byte budget; users do not lose their previously entered message.
    const oversized = TextEditingValue(text: 'şşşş😀');
    expect(
      formatter.formatEditUpdate(turkishAtLimit, oversized),
      turkishAtLimit,
    );
  });

  test('regional chat uses the Connect room message routes', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET') {
        return http.Response(
          jsonEncode([
            {'id': 31, 'room_id': 9, 'username': 'ada', 'body': 'Merhaba'},
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      expect(jsonDecode(request.body), {
        'room_id': 9,
        'body': 'BEN topluluk',
      });
      return http.Response(
        jsonEncode({'ok': true, 'id': 32}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiConnectRepository(api);
      final messages = await repository.listRegionalMessages(9);
      expect(messages.single['username'], 'ada');
      await repository.sendRegionalMessage(
        roomId: 9,
        body: ' BEN topluluk ',
      );
      expect(requests.map((r) => '${r.method} ${r.url.path}').toList(), [
        'GET /api/regional/messages',
        'POST /api/regional/messages',
      ]);
      expect(requests.first.url.queryParameters['room_id'], '9');
      expect(jsonDecode(requests.last.body), {
        'room_id': 9,
        'body': 'BEN topluluk',
      });
    } finally {
      await api.close();
    }
  });

  test('regional chat rejects invalid rooms and empty messages', () async {
    var calls = 0;
    final api = ApiClient(
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
      baseUrl: 'https://api.example.test/api',
    );
    final repository = ApiConnectRepository(api);
    try {
      await expectLater(repository.listRegionalMessages(0), throwsArgumentError);
      await expectLater(
        repository.sendRegionalMessage(roomId: 2, body: '   '),
        throwsArgumentError,
      );
      expect(calls, 0);
    } finally {
      await api.close();
    }
  });

  test('admin map ad creation sends UTC campaign timestamps', () async {
    http.Request? captured;
    final api = ApiClient(
      client: MockClient((request) async {
        captured = request;
        return http.Response(
          jsonEncode({'ok': true, 'id': 91, 'status': 'draft'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      final repository = ApiConnectRepository(api);
      final endsAt = DateTime.now().add(const Duration(days: 7));
      await repository.createAdminMapAd(
        businessName: 'BEN UTC Test',
        category: 'Kafe',
        address: 'Beylikdüzü, Istanbul, Türkiye',
        description: 'UTC schedule test',
        latitude: 41.003815,
        longitude: 28.637288,
        endsAt: endsAt,
      );

      final body = jsonDecode(captured!.body) as Map<String, dynamic>;
      final start = DateTime.parse(body['starts_at'] as String);
      final end = DateTime.parse(body['ends_at'] as String);
      expect(start.isUtc, isTrue);
      expect(end.isUtc, isTrue);
      expect((body['starts_at'] as String).endsWith('Z'), isTrue);
      expect((body['ends_at'] as String).endsWith('Z'), isTrue);
      expect(captured!.url.path, '/api/admin/map-ads');
    } finally {
      await api.close();
    }
  });

  test('admin map ads list parses items envelope and publishes selected campaign', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET') {
        expect(request.url.path, '/api/admin/map-ads');
        expect(request.url.queryParameters['limit'], '100');
        return http.Response(
          jsonEncode({
            'ok': true,
            'items': [
              {
                'id': 31,
                'business_name': 'BEN Test Cafe',
                'status': 'draft',
                'lat': 41.0082,
                'lng': 28.9784,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      expect(request.url.path, '/api/admin/map-ads/31/status');
      expect(jsonDecode(request.body), {'status': 'active'});
      return http.Response(
        jsonEncode({'ok': true, 'updated': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiConnectRepository(api);
      final campaigns = await repository.listAdminMapAds();
      expect(campaigns, hasLength(1));
      expect(campaigns.single['id'], 31);
      expect(campaigns.single['status'], 'draft');
      await repository.setAdminMapAdStatus(31, 'active');
      expect(requests.map((r) => '${r.method} ${r.url.path}').toList(), [
        'GET /api/admin/map-ads',
        'POST /api/admin/map-ads/31/status',
      ]);
    } finally {
      await api.close();
    }
  });

  test('admin announcements list and send through Connect', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (request.method == 'GET') {
        expect(request.url.path, '/api/admin/notifications');
        expect(request.url.queryParameters['limit'], '50');
        return http.Response(
          jsonEncode([{'id': 8, 'title': 'BEN güncellemesi', 'recipient_count': 10}]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      expect(request.url.path, '/api/admin/notifications');
      expect(jsonDecode(request.body), {
        'audience': 'user',
        'user_id': 4,
        'title': 'BEN güncellemesi',
        'body': 'Yeni özellikler yayında.',
      });
      return http.Response(
        jsonEncode({'ok': true, 'recipient_count': 1, 'announcement_id': 8}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiConnectRepository(api);
      final history = await repository.listAdminAnnouncements(limit: 50);
      expect(history.single['id'], 8);
      final result = await repository.sendAdminAnnouncement(
        audience: 'user',
        targetUserId: 4,
        title: 'BEN güncellemesi',
        body: 'Yeni özellikler yayında.',
      );
      expect(result['recipient_count'], 1);
      expect(requests.map((r) => '${r.method} ${r.url.path}').toList(), [
        'GET /api/admin/notifications',
        'POST /api/admin/notifications',
      ]);
    } finally {
      await api.close();
    }
  });

  test('admin announcement send rejects invalid audience and content', () async {
    var calls = 0;
    final api = ApiClient(
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
      baseUrl: 'https://api.example.test/api',
    );
    final repository = ApiConnectRepository(api);
    try {
      await expectLater(
        repository.sendAdminAnnouncement(
          audience: 'user',
          title: 'Başlık',
          body: 'Mesaj',
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.sendAdminAnnouncement(
          audience: 'unknown',
          title: 'Başlık',
          body: 'Mesaj',
        ),
        throwsArgumentError,
      );
      expect(calls, 0);
    } finally {
      await api.close();
    }
  });

}
