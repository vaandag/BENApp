import '../../../core/network/api_client.dart';
import '../domain/world_location.dart';
import '../domain/world_repository_contract.dart';

/// BEN API adapter for World region and regional-room operations.
final class ApiWorldRepository implements WorldRepositoryContract {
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
