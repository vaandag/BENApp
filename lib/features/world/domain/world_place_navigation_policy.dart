import 'world_place.dart';

/// Camera and framing rules for hierarchical BEN World place discovery.
final class WorldPlaceNavigationPolicy {
  const WorldPlaceNavigationPolicy._();

  static double zoomForCategory(String rawCategory) {
    final category = rawCategory.trim().toLowerCase();

    if (const {'country', 'state', 'province', 'region'}.contains(category)) {
      return 8.8;
    }
    if (const {
      'city',
      'administrative',
      'municipality',
      'county',
    }.contains(category)) {
      return 11.4;
    }
    if (const {
      'district',
      'borough',
      'town',
      'city_district',
    }.contains(category)) {
      return 12.7;
    }
    if (const {
      'suburb',
      'neighbourhood',
      'neighborhood',
      'quarter',
      'village',
      'hamlet',
      'locality',
    }.contains(category)) {
      return 14.1;
    }
    if (const {
      'road',
      'street',
      'residential',
      'highway',
      'attraction',
      'museum',
      'restaurant',
      'building',
    }.contains(category)) {
      return 16.1;
    }
    return 13.2;
  }

  static double tiltForZoom(double zoom, {required double currentTilt}) {
    if (!zoom.isFinite) return 46;
    if (zoom <= 12) return 36;
    if (zoom <= 14) return 46;
    return currentTilt.isFinite
        ? (currentTilt < 52 ? 52 : currentTilt)
        : 52;
  }

  /// Tiny/degenerate provider boxes are point locations, not useful camera
  /// extents. Antimeridian-crossing boxes are measured using wrapped longitude.
  static bool shouldFitBounds(WorldPlaceBounds? bounds) {
    if (bounds == null) return false;

    final latitudeSpan = bounds.north - bounds.south;
    final longitudeSpan = bounds.west <= bounds.east
        ? bounds.east - bounds.west
        : (180 - bounds.west) + (bounds.east + 180);

    return latitudeSpan >= 0.0005 || longitudeSpan >= 0.0005;
  }
}
