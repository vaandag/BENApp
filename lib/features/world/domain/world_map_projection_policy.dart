/// Canonical coordinate validation shared by BEN World map layers.
final class WorldMapGeoCoordinate {
  const WorldMapGeoCoordinate({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;

  /// Parses API values and rejects missing, non-finite or out-of-range points.
  static WorldMapGeoCoordinate? tryParse(Object? latitude, Object? longitude) {
    final parsedLatitude = double.tryParse(latitude?.toString() ?? '');
    final parsedLongitude = double.tryParse(longitude?.toString() ?? '');
    if (parsedLatitude == null ||
        parsedLongitude == null ||
        !parsedLatitude.isFinite ||
        !parsedLongitude.isFinite ||
        parsedLatitude < -90 ||
        parsedLatitude > 90 ||
        parsedLongitude < -180 ||
        parsedLongitude > 180) {
      return null;
    }
    return WorldMapGeoCoordinate(
      latitude: parsedLatitude,
      longitude: parsedLongitude,
    );
  }
}

/// One buffer keeps cached gesture pins and settled viewport pins consistent.
abstract final class WorldMapProjectedPointPolicy {
  static const double minX = -120;
  static const double maxX = 2200;
  static const double minY = -140;
  static const double maxY = 3200;

  static bool isWithinViewportBuffer(double x, double y) =>
      x.isFinite &&
      y.isFinite &&
      x >= minX &&
      x <= maxX &&
      y >= minY &&
      y <= maxY;
}
