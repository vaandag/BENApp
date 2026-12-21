/// Stable, coarse viewport identity for map-layer API requests.
abstract final class WorldMapViewportSignature {
  static String create({
    required double south,
    required double west,
    required double north,
    required double east,
    int decimalPlaces = 3,
  }) {
    if (decimalPlaces < 0 || decimalPlaces > 6) {
      throw ArgumentError.value(
        decimalPlaces,
        'decimalPlaces',
        'Must be between 0 and 6.',
      );
    }
    for (final entry in <String, double>{
      'south': south,
      'west': west,
      'north': north,
      'east': east,
    }.entries) {
      if (!entry.value.isFinite) {
        throw ArgumentError.value(entry.value, entry.key, 'Must be finite.');
      }
    }
    if (south.abs() > 90 ||
        north.abs() > 90 ||
        west.abs() > 180 ||
        east.abs() > 180) {
      throw ArgumentError('Viewport coordinates are outside geographic limits.');
    }

    final lowerLatitude = south < north ? south : north;
    final upperLatitude = south < north ? north : south;
    // Do not sort longitudes: west > east is a valid antimeridian-crossing box.
    return <double>[lowerLatitude, west, upperLatitude, east]
        .map((value) => value.toStringAsFixed(decimalPlaces))
        .join(':');
  }
}

/// Small TTL cache policy for viewport-scoped map data.
abstract final class WorldMapViewportQueryCache {
  static const defaultTtl = Duration(seconds: 45);

  static bool canReuse({
    required String requestedSignature,
    required String cachedSignature,
    required DateTime? cachedAt,
    required DateTime now,
    Duration ttl = defaultTtl,
  }) {
    if (requestedSignature.isEmpty ||
        requestedSignature != cachedSignature ||
        cachedAt == null ||
        ttl <= Duration.zero ||
        now.isBefore(cachedAt)) {
      return false;
    }
    return now.difference(cachedAt) < ttl;
  }
}
