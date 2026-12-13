import '../../../core/network/api_client.dart';
import '../domain/world_location.dart';
import '../domain/world_place.dart';
import '../domain/world_place_search_repository_contract.dart';
import '../domain/world_repository_contract.dart';
import '../domain/world_map_ads_repository_contract.dart';

/// BEN API adapter for World region and regional-room operations.
final class ApiWorldRepository implements WorldRepositoryContract, WorldPlaceSearchRepositoryContract, WorldMapAdsRepositoryContract {
  const ApiWorldRepository(this._api);

  final ApiClient _api;

  @override
  Future<WorldRegion> resolveRegion(
    double latitude,
    double longitude,
  ) async {
    _validateCoordinates(latitude, longitude);
    final result = _asMap(
      await _api.get(
        'regions/resolve',
        query: _coordinateQuery(latitude, longitude),
      ),
    );
    return WorldRegion.fromJson(result);
  }

  @override
  Future<List<WorldPlace>> searchPlaces(String query, {int limit = 8}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.length < 3 || cleanQuery.length > 100 ||
        limit < 1 || limit > 8) {
      throw ArgumentError('Yer araması 3-100 karakter ve en fazla 8 sonuç olmalı.');
    }
    final result = _asMap(
      await _api.get('places/search', query: {
        'q': cleanQuery,
        'limit': '$limit',
      }),
    );
    final rows = result['places'];
    if (rows is! List) {
      throw const FormatException('BEN yer arama yanıtı geçersiz.');
    }
    return rows
        .whereType<Map>()
        .map((row) => WorldPlace.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  @override
  Future<RegionalRoom> getOrCreateRegionalRoom(
    double latitude,
    double longitude,
  ) async {
    _validateCoordinates(latitude, longitude);
    final result = _asMap(
      await _api.get(
        'regional/rooms',
        query: _coordinateQuery(latitude, longitude),
      ),
    );
    final room = result['room'];
    if (room is! Map) {
      throw const FormatException('BEN bölgesel oda bilgisi alınamadı.');
    }
    return RegionalRoom.fromJson(Map<String, dynamic>.from(room));
  }

  @override
  Future<List<Map<String, dynamic>>> listMapAds({
    required double south,
    required double west,
    required double north,
    required double east,
  }) async {
    final result = _asMap(
      await _api.get('map/ads', query: {
        'south': south.toStringAsFixed(6),
        'west': west.toStringAsFixed(6),
        'north': north.toStringAsFixed(6),
        'east': east.toStringAsFixed(6),
        'limit': '60',
      }),
    );
    final rows = result['items'];
    if (rows is! List) {
      throw const FormatException('BEN harita reklamı yanıtı geçersiz.');
    }
    return rows.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Map<String, String> _coordinateQuery(double latitude, double longitude) => {
        'lat': latitude.toStringAsFixed(6),
        'lng': longitude.toStringAsFixed(6),
      };

  void _validateCoordinates(double latitude, double longitude) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError('Geçerli enlem ve boylam gerekli.');
    }
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is! Map) {
      throw const FormatException('BEN World sunucu yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(value);
  }
}
