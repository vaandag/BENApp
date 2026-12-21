import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/world/data/api_world_repository.dart';
import 'package:benapp/features/world/domain/world_place.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('region resolution preserves the World route and coordinates', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/regions/resolve');
      expect(request.url.queryParameters['lat'], '41.001000');
      expect(request.url.queryParameters['lng'], '28.601000');
      return http.Response(
        jsonEncode({
          'ok': true,
          'region': 'Beylikduzu',
          'country': 'TR',
          'lat': 41.001,
          'lng': 28.601,
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final region = await ApiWorldRepository(api).resolveRegion(41.001, 28.601);
      expect(region.region, 'Beylikduzu');
      expect(region.country, 'TR');
      expect(region.latitude, 41.001);
    } finally {
      await api.close();
    }
  });

  test('regional room lookup parses the existing response envelope', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/regional/rooms');
      return http.Response(
        jsonEncode({
          'ok': true,
          'room_id': 7,
          'region': 'Istanbul',
          'country': 'TR',
          'room': {
            'id': 7,
            'slug': 'tr-istanbul',
            'name': 'Istanbul',
            'country': 'TR',
          },
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final room = await ApiWorldRepository(api).getOrCreateRegionalRoom(41.0, 29.0);
      expect(room.id, 7);
      expect(room.slug, 'tr-istanbul');
      expect(room.name, 'Istanbul');
    } finally {
      await api.close();
    }
  });

  test('map ad discovery reads sponsored items for the visible viewport', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/map/ads');
      expect(request.url.queryParameters, {
        'south': '40.950000',
        'west': '28.550000',
        'north': '41.080000',
        'east': '28.750000',
        'limit': '60',
      });
      return http.Response(
        jsonEncode({
          'ok': true,
          'items': [
            {
              'id': 9,
              'business_name': 'BEN Beylikdüzü',
              'lat': 41.003815,
              'lng': 28.637288,
              'is_sponsored': true,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final ads = await ApiWorldRepository(api).listMapAds(
        south: 40.95,
        west: 28.55,
        north: 41.08,
        east: 28.75,
      );
      expect(ads, hasLength(1));
      expect(ads.single['business_name'], 'BEN Beylikdüzü');
      expect(ads.single['is_sponsored'], isTrue);
    } finally {
      await api.close();
    }
  });


  test('featured map-place discovery reads the active viewport envelope', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/map/featured-places');
      expect(request.url.queryParameters, {
        'south': '40.950000',
        'west': '28.550000',
        'north': '41.080000',
        'east': '28.750000',
        'limit': '60',
      });
      return http.Response(
        jsonEncode({
          'ok': true,
          'items': [
            {
              'id': 17,
              'title': 'Galata Keşif Noktası',
              'kind': 'editorial',
              'lat': 41.0256,
              'lng': 28.9741,
              'is_featured_place': true,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final places = await ApiWorldRepository(api).listMapFeaturedPlaces(
        south: 40.95,
        west: 28.55,
        north: 41.08,
        east: 28.75,
      );
      expect(places, hasLength(1));
      expect(places.single['title'], 'Galata Keşif Noktası');
      expect(places.single['kind'], 'editorial');
      expect(places.single['is_featured_place'], isTrue);
    } finally {
      await api.close();
    }
  });

  test('admin featured places create as drafts and status is a separate action', () async {
    var postCount = 0;
    final client = MockClient((request) async {
      postCount++;
      expect(request.method, 'POST');
      if (request.url.path == '/api/admin/map/featured-places') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['title'], 'BEN Test Meydanı');
        expect(body['kind'], 'public_point');
        expect(body['category'], 'Topluluk');
        expect(body['lat'], 41.0);
        expect(body['lng'], 29.0);
        expect(body['starts_at'], isA<String>());
        expect(body['ends_at'], isA<String>());
        expect(body.containsKey('status'), isFalse);
        return http.Response(
          jsonEncode({'ok': true, 'id': 31, 'status': 'draft'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      expect(request.url.path, '/api/admin/map/featured-places/31/status');
      expect(jsonDecode(request.body), {'status': 'active'});
      return http.Response(
        jsonEncode({'ok': true, 'updated': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiWorldRepository(api);
      final id = await repository.createAdminFeaturedPlace(
        title: 'BEN Test Meydanı',
        kind: 'public_point',
        category: 'Topluluk',
        address: 'İstanbul, Türkiye',
        description: 'Test content',
        latitude: 41,
        longitude: 29,
        endsAt: DateTime.now().add(const Duration(days: 30)),
      );
      expect(id, 31);
      await repository.setAdminFeaturedPlaceStatus(id, 'active');
      expect(postCount, 2);
    } finally {
      await api.close();
    }
  });

  test('featured place bounds and payload fields validate before network access', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response('{}', 200);
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiWorldRepository(api);
      await expectLater(
        repository.listMapFeaturedPlaces(
          south: 42,
          west: 28,
          north: 41,
          east: 29,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.listMapWorldEvents(
          south: 41,
          west: 28,
          north: 41,
          east: 29,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.createAdminFeaturedPlace(
          title: 'Invalid',
          kind: 'arbitrary',
          category: 'Other',
          address: 'Istanbul',
          description: '',
          latitude: 41,
          longitude: 29,
          endsAt: DateTime.now().add(const Duration(days: 1)),
        ),
        throwsArgumentError,
      );
      expect(calls, 0);
    } finally {
      await api.close();
    }
  });


  test('public World Event map discovery parses the viewport envelope', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/world/events');
      expect(request.url.queryParameters, {
        'south': '40.950000',
        'west': '28.550000',
        'north': '41.080000',
        'east': '28.750000',
        'limit': '120',
      });
      return http.Response(
        jsonEncode({
          'ok': true,
          'items': [
            {
              'id': 41,
              'event_id': 41,
              'event_source': 'world',
              'title': 'BEN World buluşması',
              'category': 'meetup',
              'latitude': 41.01,
              'longitude': 28.65,
              'going_count': 12,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final events = await ApiWorldRepository(api).listMapWorldEvents(
        south: 40.95,
        west: 28.55,
        north: 41.08,
        east: 28.75,
      );
      expect(events, hasLength(1));
      expect(events.single['event_id'], 41);
      expect(events.single['title'], 'BEN World buluşması');
      expect(events.single['going_count'], 12);
    } finally {
      await api.close();
    }
  });

  test('World Event proposal always sends validated details without publication status', () async {
    final start = DateTime.now().toUtc().add(const Duration(days: 2));
    final end = start.add(const Duration(hours: 3));
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/world/events');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['title'], 'İstanbul fotoğraf buluşması');
      expect(body['category'], 'meetup');
      expect(body['location_name'], 'Moda sahili');
      expect(body['latitude'], 40.9841);
      expect(body['longitude'], 29.0252);
      expect(body['capacity'], 25);
      expect(body['starts_at'], start.toIso8601String());
      expect(body['ends_at'], end.toIso8601String());
      expect(body.containsKey('status'), isFalse);
      return http.Response(
        jsonEncode({'ok': true, 'id': 52, 'status': 'pending'}),
        201,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final id = await ApiWorldRepository(api).createWorldEvent(
        title: ' İstanbul fotoğraf buluşması ',
        description: 'Birlikte fotoğraf çekelim.',
        category: 'meetup',
        locationName: 'Moda sahili',
        latitude: 40.9841,
        longitude: 29.0252,
        startsAt: start,
        endsAt: end,
        capacity: 25,
      );
      expect(id, 52);
    } finally {
      await api.close();
    }
  });


  test('World Event edit returns the event to moderation with its full payload', () async {
    final start = DateTime.now().toUtc().add(const Duration(days: 3));
    final end = start.add(const Duration(hours: 4));
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/world/events/52/edit');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['title'], 'Updated World event');
      expect(body['description'], 'Revised description');
      expect(body['category'], 'festival');
      expect(body['location_name'], 'Moda sahili');
      expect(body['latitude'], 40.9841);
      expect(body['longitude'], 29.0252);
      expect(body['capacity'], 40);
      expect(body.containsKey('status'), isFalse);
      expect(DateTime.parse(body['starts_at'] as String).toUtc(), start);
      expect(DateTime.parse(body['ends_at'] as String).toUtc(), end);
      return http.Response(
        jsonEncode({'ok': true, 'updated': true, 'status': 'pending'}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      await ApiWorldRepository(api).editWorldEvent(
        eventId: 52,
        title: ' Updated World event ',
        description: 'Revised description',
        category: 'festival',
        locationName: 'Moda sahili',
        latitude: 40.9841,
        longitude: 29.0252,
        startsAt: start,
        endsAt: end,
        capacity: 40,
      );
    } finally {
      await api.close();
    }
  });

  test('World Event details, RSVP and cancellation use independent endpoints', () async {
    var call = 0;
    final client = MockClient((request) async {
      call++;
      if (call == 1) {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/world/events/52');
        return http.Response(
          jsonEncode({'ok': true, 'event': {'id': 52, 'title': 'World event'}}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (call == 2) {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/world/events/52/rsvp');
        expect(jsonDecode(request.body), {'status': 'going'});
        return http.Response(
          jsonEncode({'ok': true, 'status': 'going'}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      expect(request.method, 'POST');
      expect(request.url.path, '/api/world/events/52/cancel');
      return http.Response(
        jsonEncode({'ok': true, 'cancelled': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiWorldRepository(api);
      expect((await repository.getWorldEvent(52))['title'], 'World event');
      expect(await repository.updateWorldEventRsvp(eventId: 52, status: 'going'), 'going');
      await repository.cancelWorldEvent(52);
      expect(call, 3);
    } finally {
      await api.close();
    }
  });



  test('World Event chat reads paged group messages and sends to its own endpoint', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      if (calls == 1) {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/world/events/52/chat');
        expect(request.url.queryParameters, {'limit': '30', 'before_id': '90'});
        return http.Response(
          jsonEncode({
            'ok': true,
            'items': [
              {
                'id': 91,
                'event_id': 52,
                'user_id': 14,
                'username': 'attendee',
                'body': 'Etkinlikte görüşürüz!',
              },
            ],
            'next_cursor': 91,
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      expect(request.method, 'POST');
      expect(request.url.path, '/api/world/events/52/chat');
      expect(jsonDecode(request.body), {'body': 'Merhaba grup!'});
      return http.Response(
        jsonEncode({'ok': true, 'id': 92}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiWorldRepository(api);
      final messages = await repository.listWorldEventChatMessages(
        52,
        beforeId: 90,
        limit: 30,
      );
      expect(messages, hasLength(1));
      expect(messages.single['username'], 'attendee');
      expect(await repository.sendWorldEventChatMessage(
        eventId: 52,
        body: ' Merhaba grup! ',
      ), 92);
      expect(calls, 2);
    } finally {
      await api.close();
    }
  });

  test('World Event chat rejects invalid IDs, cursors, limits and message bodies locally', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response('{}', 200);
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiWorldRepository(api);
      await expectLater(
        repository.listWorldEventChatMessages(0),
        throwsArgumentError,
      );
      await expectLater(
        repository.listWorldEventChatMessages(52, beforeId: 0),
        throwsArgumentError,
      );
      await expectLater(
        repository.listWorldEventChatMessages(52, limit: 101),
        throwsArgumentError,
      );
      await expectLater(
        repository.sendWorldEventChatMessage(eventId: 52, body: '  '),
        throwsArgumentError,
      );
      await expectLater(
        repository.sendWorldEventChatMessage(
          eventId: 52,
          body: List<String>.filled(2001, 'x').join(),
        ),
        throwsArgumentError,
      );
      expect(calls, 0);
    } finally {
      await api.close();
    }
  });

  test('admin World Event review reads bounded queue and records moderator decision', () async {
    var call = 0;
    final client = MockClient((request) async {
      call++;
      if (call == 1) {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/admin/world-events');
        expect(request.url.queryParameters, {'status': 'pending', 'limit': '200'});
        return http.Response(
          jsonEncode({
            'ok': true,
            'items': [
              {
                'id': 52,
                'title': 'İstanbul fotoğraf buluşması',
                'status': 'pending',
                'organizer_username': 'organizer',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      expect(request.method, 'POST');
      expect(request.url.path, '/api/admin/world-events/52/status');
      expect(jsonDecode(request.body), {
        'status': 'active',
        'moderation_note': 'İnceleme tamamlandı.',
      });
      return http.Response(
        jsonEncode({'ok': true, 'updated': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiWorldRepository(api);
      final pending = await repository.listAdminWorldEvents(limit: 999);
      expect(pending, hasLength(1));
      expect(pending.single['organizer_username'], 'organizer');
      await repository.setAdminWorldEventStatus(
        eventId: 52,
        status: 'active',
        moderationNote: ' İnceleme tamamlandı. ',
      );
      expect(call, 2);
    } finally {
      await api.close();
    }
  });

  test('admin World Event review validates status, ID and moderation note before network', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response('{}', 200);
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiWorldRepository(api);
      await expectLater(
        repository.listAdminWorldEvents(status: 'all'),
        throwsArgumentError,
      );
      await expectLater(
        repository.setAdminWorldEventStatus(
          eventId: 0,
          status: 'active',
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.setAdminWorldEventStatus(
          eventId: 52,
          status: 'published',
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.setAdminWorldEventStatus(
          eventId: 52,
          status: 'rejected',
          moderationNote: List<String>.filled(501, 'x').join(),
        ),
        throwsArgumentError,
      );
      expect(calls, 0);
    } finally {
      await api.close();
    }
  });

  test('World Event client validates viewport and proposals before network access', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response('{}', 200);
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiWorldRepository(api);
      await expectLater(
        repository.listMapWorldEvents(south: 42, west: 28, north: 41, east: 29),
        throwsArgumentError,
      );
      final start = DateTime.now().toUtc().add(const Duration(days: 2));
      await expectLater(
        repository.createWorldEvent(
          title: 'Invalid event',
          description: '',
          category: 'invalid',
          locationName: 'Test place',
          latitude: 41,
          longitude: 29,
          startsAt: start,
          endsAt: start.add(const Duration(hours: 1)),
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.updateWorldEventRsvp(eventId: 52, status: 'maybe'),
        throwsArgumentError,
      );
      expect(calls, 0);
    } finally {
      await api.close();
    }
  });

  test('place search sends a bounded query and parses named places', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/places/search');
      expect(request.url.queryParameters, {'q': 'Galata Kulesi', 'limit': '6'});
      return http.Response(
        jsonEncode({
          'ok': true,
          'attribution': '© OpenStreetMap contributors',
          'places': [
            {
              'name': 'Galata Kulesi',
              'display_name': 'Galata Kulesi, Beyoğlu, İstanbul, Türkiye',
              'lat': '41.0256',
              'lng': '28.9741',
              'category': 'attraction',
              'bounds': {
                'south': 41.00,
                'west': 28.90,
                'north': 41.10,
                'east': 29.05,
              },
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final places = await ApiWorldRepository(api).searchPlaces(
        '  Galata Kulesi  ',
        limit: 6,
      );
      expect(places, hasLength(1));
      expect(places.single.name, 'Galata Kulesi');
      expect(places.single.latitude, 41.0256);
      expect(places.single.longitude, 28.9741);
      expect(places.single.category, 'attraction');
      expect(places.single.bounds?.south, 41.00);
      expect(places.single.bounds?.west, 28.90);
      expect(places.single.bounds?.north, 41.10);
      expect(places.single.bounds?.east, 29.05);
    } finally {
      await api.close();
    }
  });

  test('malformed place bounds are ignored without rejecting the search result', () {
    final place = WorldPlace.fromJson({
      'name': 'Test city',
      'display_name': 'Test city, Türkiye',
      'lat': 41,
      'lng': 29,
      'category': 'city',
      'bounds': {
        'south': 42,
        'west': 28,
        'north': 41,
        'east': 30,
      },
    });
    expect(place.bounds, isNull);
  });

  test('place search validates query and result limit before network access', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response('{}', 200);
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiWorldRepository(api);
      await expectLater(repository.searchPlaces('ab'), throwsArgumentError);
      await expectLater(repository.searchPlaces('Istanbul', limit: 9), throwsArgumentError);
      expect(calls, 0);
    } finally {
      await api.close();
    }
  });

  test('invalid coordinates are rejected before reaching the network', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response('{}', 200);
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiWorldRepository(api);
      await expectLater(repository.resolveRegion(91, 29), throwsArgumentError);
      await expectLater(
        repository.getOrCreateRegionalRoom(41, double.nan),
        throwsArgumentError,
      );
      expect(calls, 0);
    } finally {
      await api.close();
    }
  });
}
