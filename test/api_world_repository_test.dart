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
