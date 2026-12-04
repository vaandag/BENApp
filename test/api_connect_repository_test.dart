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
  test('typed notification methods preserve inbox and read actions', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      dynamic body;
      if (request.url.path == '/api/notifications') {
        body = [
          {'id': 4, 'type': 'like', 'is_read': 0},
        ];
      } else if (request.url.path == '/api/notifications/unread-count') {
        body = {'count': 3};
      } else {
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
      final notifications = await repository.listNotifications(userId: 7);
      expect(notifications.single['id'], 4);
      expect(await repository.unreadNotificationCount(), 3);
      await repository.markNotificationRead(4);
      await repository.markAllNotificationsRead();
      await repository.deleteNotification(5);

      expect(requests.map((r) => '${r.method} ${r.url.path}').toList(), [
        'GET /api/notifications',
        'GET /api/notifications/unread-count',
        'POST /api/notifications/4/read',
        'POST /api/notifications/read',
        'DELETE /api/notifications/5',
      ]);
      expect(requests.first.url.queryParameters['user_id'], '7');
    } finally {
      await api.close();
    }
  });

  test('typed notification mutations reject invalid identifiers', () async {
    final api = ApiClient(
      client: MockClient((_) async => http.Response('{}', 200)),
      baseUrl: 'https://api.example.test/api',
    );
    final repository = ApiConnectRepository(api);
    try {
      await expectLater(
        repository.markNotificationRead(0),
        throwsArgumentError,
      );
      await expectLater(
        repository.deleteNotification(-1),
        throwsArgumentError,
      );
    } finally {
      await api.close();
    }
  });

  test('named live methods preserve listing, ICE and session routes', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      if (request.url.path == '/api/live' && request.method == 'GET') {
        return http.Response(
          jsonEncode([{'id': 8, 'title': 'Test live'}]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/live/ice-servers') {
        return http.Response(
          jsonEncode({'ice_servers': [{'urls': ['stun:test']}], 'turn_available': false}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/live' && request.method == 'POST') {
        expect(jsonDecode(request.body), {'title': 'Test live', 'host_peer_id': 'host-1'});
      }
      if (request.url.path == '/api/live/8/join') {
        expect(jsonDecode(request.body), {'peer_id': 'viewer-1'});
        return http.Response(
          jsonEncode({'ok': true, 'live_id': 8, 'host_peer_id': 'host-1'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response(
        jsonEncode({'ok': true, 'id': 8}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiConnectRepository(api);
      final lives = await repository.listLiveSessions();
      expect(lives.single['id'], 8);
      final ice = await repository.getLiveIceServers();
      expect(ice['turn_available'], false);
      final started = await repository.startLiveSession(
        title: 'Test live',
        hostPeerId: 'host-1',
      );
      expect(started['id'], 8);
      final joined = await repository.joinLiveSession(8, peerId: 'viewer-1');
      expect(joined['host_peer_id'], 'host-1');
      expect(calls, [
        'GET /api/live',
        'GET /api/live/ice-servers',
        'POST /api/live',
        'POST /api/live/8/join',
      ]);
    } finally {
      await api.close();
    }
  });

  test('live signaling, heartbeat, leave and stop keep payload contracts', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(
        jsonEncode({'ok': true, 'peers': [], 'signals': []}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiConnectRepository(api);
      final peers = await repository.getLivePeers(9);
      expect(peers['peers'], isEmpty);
      final signals = await repository.getLiveSignals(9, peerId: 'host-9');
      expect(signals['signals'], isEmpty);
      await repository.sendLiveSignal(
        9,
        fromPeer: 'host-9',
        toPeer: 'viewer-9',
        kind: 'offer',
        payload: {'sdp': 'v=0'},
      );
      await repository.heartbeatLiveSession(9, peerId: 'host-9');
      await repository.leaveLiveSession(9, peerId: 'viewer-9');
      await repository.stopLiveSession(9);

      expect(requests.map((r) => '${r.method} ${r.url.path}').toList(), [
        'GET /api/live/9/peers',
        'GET /api/live/9/signals',
        'POST /api/live/9/signal',
        'POST /api/live/9/heartbeat',
        'POST /api/live/9/leave',
        'POST /api/live/9/stop',
      ]);
      expect(requests[1].url.queryParameters['peer_id'], 'host-9');
      expect(jsonDecode(requests[2].body), {
        'from_peer': 'host-9',
        'to_peer': 'viewer-9',
        'kind': 'offer',
        'payload': {'sdp': 'v=0'},
      });
      expect(jsonDecode(requests[3].body), {'peer_id': 'host-9'});
      expect(jsonDecode(requests[4].body), {'peer_id': 'viewer-9'});
      expect(requests[5].body, isEmpty);
    } finally {
      await api.close();
    }
  });
}


