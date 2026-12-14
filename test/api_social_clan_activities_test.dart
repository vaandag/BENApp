import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/social/data/api_social_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('clan activity APIs map coordinates, RSVP and shared contribution', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');

      if (request.url.path == '/api/map/clan-events') {
        expect(request.url.queryParameters, {
          'south': '40.9',
          'west': '29.0',
          'north': '41.0',
          'east': '29.1',
        });
        return http.Response(
          jsonEncode({
            'events': [{
              'event_id': 8,
              'clan_id': 3,
              'clan_name': 'İstanbul Kaşifleri',
              'latitude': 40.9841,
              'longitude': 29.0252,
            }],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }

      if (request.url.path == '/api/clans/3/activities') {
        return http.Response(
          jsonEncode({
            'events': [{'id': 8, 'location_name': 'Moda sahili', 'latitude': 40.98, 'longitude': 29.02}],
            'missions': [{'id': 11, 'progress_count': 2, 'target_count': 4}],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/events' && request.method == 'POST') {
        final payload = jsonDecode(request.body) as Map<String, dynamic>;
        expect(payload, {
          'title': 'Sahil buluşması',
          'description': 'Fotoğraf yürüyüşü',
          'location_name': 'Moda sahili',
          'latitude': 40.9841,
          'longitude': 29.0252,
          'starts_at': '2027-01-02T10:00:00.000Z',
          'ends_at': '2027-01-02T12:00:00.000Z',
          'capacity': 24,
        });
        return http.Response(
          jsonEncode({'ok': true, 'id': 8}),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/missions' && request.method == 'POST') {
        expect(jsonDecode(request.body), {
          'title': 'Beş yeni nokta keşfet',
          'description': 'Klanla birlikte.',
          'target_count': 5,
          'ends_at': '2027-01-09T12:00:00.000Z',
          'location_name': 'Moda sahili',
          'latitude': 40.9841,
          'longitude': 29.0252,
        });
        return http.Response(
          jsonEncode({'ok': true, 'id': 11}),
          201,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/missions/11/contribute') {
        expect(jsonDecode(request.body), {
          'latitude': 40.9842,
          'longitude': 29.0253,
          'accuracy': 12.0,
        });
        return http.Response(
          jsonEncode({
            'ok': true,
            'already_contributed': false,
            'progress_count': 3,
            'target_count': 5,
            'status': 'active',
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/clans/3/events/8/rsvp') {
        expect(jsonDecode(request.body), {'status': 'going'});
      }
      if (request.url.path == '/api/clans/3/events/8/attendance') {
        expect(jsonDecode(request.body), {'user_id': 9});
      }
      return http.Response(
        jsonEncode({'ok': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiSocialRepository(api);
      final activities = await repository.getClanActivities(3);

      final mapEvents = await repository.listClanMapEvents(
        south: 40.9,
        west: 29.0,
        north: 41.0,
        east: 29.1,
      );
      expect(mapEvents.single['clan_name'], 'İstanbul Kaşifleri');

      expect((activities['events'] as List).single['location_name'], 'Moda sahili');
      expect((activities['missions'] as List).single['progress_count'], 2);

      expect(
        await repository.createClanEvent(
          clanId: 3,
          title: 'Sahil buluşması',
          description: 'Fotoğraf yürüyüşü',
          locationName: 'Moda sahili',
          latitude: 40.9841,
          longitude: 29.0252,
          startsAt: DateTime.utc(2027, 1, 2, 10),
          endsAt: DateTime.utc(2027, 1, 2, 12),
          capacity: 24,
        ),
        8,
      );

      await repository.updateClanEventRsvp(clanId: 3, eventId: 8, status: 'going');
      await repository.cancelClanEvent(clanId: 3, eventId: 8);
      await repository.markClanEventAttended(clanId: 3, eventId: 8, userId: 9);

      expect(
        await repository.createClanMission(
          clanId: 3,
          title: 'Beş yeni nokta keşfet',
          description: 'Klanla birlikte.',
          targetCount: 5,
          endsAt: DateTime.utc(2027, 1, 9, 12),
          locationName: 'Moda sahili',
          latitude: 40.9841,
          longitude: 29.0252,
        ),
        11,
      );

      final contribution = await repository.contributeToClanMission(
        clanId: 3,
        missionId: 11,
        latitude: 40.9842,
        longitude: 29.0253,
        accuracy: 12,
      );
      expect(contribution['progress_count'], 3);
      await repository.cancelClanMission(clanId: 3, missionId: 11);

      expect(calls, [
        'GET /api/clans/3/activities',
        'GET /api/map/clan-events',
        'POST /api/clans/3/events',
        'POST /api/clans/3/events/8/rsvp',
        'POST /api/clans/3/events/8/cancel',
        'POST /api/clans/3/events/8/attendance',
        'POST /api/clans/3/missions',
        'POST /api/clans/3/missions/11/contribute',
        'POST /api/clans/3/missions/11/cancel',
      ]);
    } finally {
      await api.close();
    }
  });

  test('clan activity validation rejects malformed coordinates and counts locally', () async {
    final client = MockClient((request) async {
      fail('Invalid clan activity input must be rejected before HTTP.');
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiSocialRepository(api);
      await expectLater(
        repository.createClanEvent(
          clanId: 3,
          title: 'Etkinlik',
          description: '',
          locationName: 'Moda',
          latitude: 91,
          longitude: 29,
          startsAt: DateTime.utc(2027, 1, 2),
          endsAt: DateTime.utc(2027, 1, 3),
        ),
        throwsArgumentError,
      );

      await expectLater(
        repository.listClanMapEvents(
          south: 91,
          west: 29,
          north: 92,
          east: 30,
        ),
        throwsArgumentError,
      );

      await expectLater(
        repository.createClanMission(
          clanId: 3,
          title: 'Görev',
          description: '',
          targetCount: 1,
          endsAt: DateTime.utc(2027, 1, 3),
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.updateClanEventRsvp(clanId: 3, eventId: 8, status: 'maybe'),
        throwsArgumentError,
      );
      await expectLater(
        repository.contributeToClanMission(clanId: 3, missionId: 11, latitude: 40, longitude: null),
        throwsArgumentError,
      );
    } finally {
      await api.close();
    }
  });
}
