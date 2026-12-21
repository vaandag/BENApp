import 'dart:math' as math;

/// Geographic context selection for the map's place detail surface.
final class WorldPlaceContextPoint<T> {
  const WorldPlaceContextPoint({
    required this.value,
    required this.latitude,
    required this.longitude,
  });

  final T value;
  final double latitude;
  final double longitude;
}

/// Bounded geographic search extent for content around one named place.
final class WorldPlaceContextBounds {
  const WorldPlaceContextBounds({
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
}

/// Selects a small, nearest-first preview from records already loaded for the
/// current map viewport. It deliberately performs no repository/network work.
final class WorldPlaceContextPolicy {
  const WorldPlaceContextPolicy._();

  static List<T> nearest<T>({
    required Iterable<WorldPlaceContextPoint<T>> points,
    required double latitude,
    required double longitude,
    double radiusMeters = 450,
    int limit = 4,
  }) {
    if (!_isValidCoordinate(latitude, longitude) ||
        !radiusMeters.isFinite ||
        radiusMeters < 0 ||
        limit <= 0) {
      return <T>[];
    }

    final matches = <({T value, double distance})>[];
    for (final point in points) {
      final distance = distanceMeters(
        latitude,
        longitude,
        point.latitude,
        point.longitude,
      );
      if (distance <= radiusMeters) {
        matches.add((value: point.value, distance: distance));
      }
    }
    matches.sort((a, b) => a.distance.compareTo(b.distance));
    return List<T>.unmodifiable(
      matches.take(limit).map((match) => match.value),
    );
  }

  /// Builds a compact viewport around a place for server-authorized queries.
  /// The longitude extent wraps cleanly across the antimeridian.
  static WorldPlaceContextBounds? boundsAround({
    required double latitude,
    required double longitude,
    double radiusMeters = 700,
  }) {
    if (!_isValidCoordinate(latitude, longitude) ||
        !radiusMeters.isFinite ||
        radiusMeters <= 0) {
      return null;
    }

    const earthRadiusMeters = 6371000.0;
    final latitudePadding =
        radiusMeters / earthRadiusMeters * 180 / math.pi;
    final cosine = math.cos(_toRadians(latitude)).abs();
    final longitudePadding = cosine < 0.000001
        ? 180.0
        : (radiusMeters / (earthRadiusMeters * cosine) * 180 / math.pi)
            .clamp(0.0, 180.0)
            .toDouble();

    double normalizeLongitude(double value) =>
        ((value + 180) % 360 + 360) % 360 - 180;

    if (longitudePadding >= 180) {
      return WorldPlaceContextBounds(
        south: (latitude - latitudePadding).clamp(-90.0, 90.0).toDouble(),
        west: -180,
        north: (latitude + latitudePadding).clamp(-90.0, 90.0).toDouble(),
        east: 180,
      );
    }

    return WorldPlaceContextBounds(
      south: (latitude - latitudePadding).clamp(-90.0, 90.0).toDouble(),
      west: normalizeLongitude(longitude - longitudePadding),
      north: (latitude + latitudePadding).clamp(-90.0, 90.0).toDouble(),
      east: normalizeLongitude(longitude + longitudePadding),
    );
  }

  static double distanceMeters(
    double firstLatitude,
    double firstLongitude,
    double secondLatitude,
    double secondLongitude,
  ) {
    if (!_isValidCoordinate(firstLatitude, firstLongitude) ||
        !_isValidCoordinate(secondLatitude, secondLongitude)) {
      return double.infinity;
    }

    const earthRadiusMeters = 6371000.0;
    final latitudeDelta = _toRadians(secondLatitude - firstLatitude);
    final longitudeDelta = _toRadians(secondLongitude - firstLongitude);
    final firstLatitudeRadians = _toRadians(firstLatitude);
    final secondLatitudeRadians = _toRadians(secondLatitude);
    final haversine = math.pow(math.sin(latitudeDelta / 2), 2) +
        math.cos(firstLatitudeRadians) *
            math.cos(secondLatitudeRadians) *
            math.pow(math.sin(longitudeDelta / 2), 2);
    final bounded = haversine.clamp(0.0, 1.0).toDouble();

    return earthRadiusMeters *
        2 *
        math.atan2(math.sqrt(bounded), math.sqrt(1 - bounded));
  }

  static double _toRadians(double degrees) => degrees * math.pi / 180;

  static bool _isValidCoordinate(double latitude, double longitude) =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;
}
