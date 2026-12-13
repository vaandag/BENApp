/// Geographic extent returned by the place provider for a named result.
final class WorldPlaceBounds {
  const WorldPlaceBounds({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  final double south;
  final double west;
  final double north;
  final double east;

  bool get crossesAntimeridian => west > east;

  static WorldPlaceBounds? tryParse(Object? value) {
    if (value is! Map) return null;
    final json = Map<String, dynamic>.from(value);
    final south = _number(json['south']);
    final west = _number(json['west']);
    final north = _number(json['north']);
    final east = _number(json['east']);
    if (south == null ||
        west == null ||
        north == null ||
        east == null ||
        !south.isFinite ||
        !west.isFinite ||
        !north.isFinite ||
        !east.isFinite ||
        south < -90 ||
        north > 90 ||
        south > north ||
        west < -180 ||
        west > 180 ||
        east < -180 ||
        east > 180) {
      return null;
    }
    return WorldPlaceBounds(
      south: south,
      west: west,
      north: north,
      east: east,
    );
  }
}

/// A named place returned by BEN's World geocoding endpoint.
final class WorldPlace {
  const WorldPlace({
    required this.name,
    required this.displayName,
    required this.latitude,
    required this.longitude,
    required this.category,
    this.bounds,
  });

  final String name;
  final String displayName;
  final double latitude;
  final double longitude;
  final String category;
  final WorldPlaceBounds? bounds;

  factory WorldPlace.fromJson(Map<String, dynamic> json) {
    final name = json['name']?.toString().trim() ?? '';
    final displayName = json['display_name']?.toString().trim() ?? '';
    final latitude = _number(json['lat']);
    final longitude = _number(json['lng']);
    final category = json['category']?.toString().trim() ?? 'place';
    if (name.isEmpty ||
        displayName.isEmpty ||
        latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw const FormatException('BEN yer arama sonucu geçersiz.');
    }
    return WorldPlace(
      name: name,
      displayName: displayName,
      latitude: latitude,
      longitude: longitude,
      category: category.isEmpty ? 'place' : category,
      bounds: WorldPlaceBounds.tryParse(json['bounds']),
    );
  }
}

double? _number(Object? value) =>
    value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
