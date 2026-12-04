import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/world/data/api_world_repository.dart';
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
