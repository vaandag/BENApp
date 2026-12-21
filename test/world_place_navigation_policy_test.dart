import 'package:benapp/features/world/domain/world_place.dart';
import 'package:benapp/features/world/domain/world_place_navigation_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WorldPlaceNavigationPolicy', () {
    test('zooms out for countries and regions', () {
      expect(WorldPlaceNavigationPolicy.zoomForCategory('country'), 8.8);
      expect(WorldPlaceNavigationPolicy.zoomForCategory('province'), 8.8);
      expect(WorldPlaceNavigationPolicy.zoomForCategory('region'), 8.8);
    });

    test('uses progressively closer framing for city, district and locality', () {
      final city = WorldPlaceNavigationPolicy.zoomForCategory('city');
      final district = WorldPlaceNavigationPolicy.zoomForCategory('district');
      final neighbourhood =
          WorldPlaceNavigationPolicy.zoomForCategory('neighbourhood');
      final place = WorldPlaceNavigationPolicy.zoomForCategory('restaurant');

      expect(city, lessThan(district));
      expect(district, lessThan(neighbourhood));
      expect(neighbourhood, lessThan(place));
    });

    test('normalizes category casing and whitespace', () {
      expect(WorldPlaceNavigationPolicy.zoomForCategory('  CITY  '), 11.4);
      expect(WorldPlaceNavigationPolicy.zoomForCategory('unknown'), 13.2);
    });

    test('returns a stable 3D tilt for each zoom range', () {
      expect(
        WorldPlaceNavigationPolicy.tiltForZoom(10, currentTilt: 58),
        36,
      );
      expect(
        WorldPlaceNavigationPolicy.tiltForZoom(13, currentTilt: 58),
        46,
      );
      expect(
        WorldPlaceNavigationPolicy.tiltForZoom(16, currentTilt: 42),
        52,
      );
      expect(
        WorldPlaceNavigationPolicy.tiltForZoom(18, currentTilt: 64),
        64,
      );
      expect(
        WorldPlaceNavigationPolicy.tiltForZoom(double.nan, currentTilt: 58),
        46,
      );
    });

    test('fits meaningful administrative and neighbourhood bounds', () {
      expect(
        WorldPlaceNavigationPolicy.shouldFitBounds(
          const WorldPlaceBounds(
            south: 40.8,
            west: 28.5,
            north: 41.2,
            east: 29.4,
          ),
        ),
        isTrue,
      );
    });

    test('keeps point-like and missing bounds on the zoom-to-coordinate path', () {
      expect(WorldPlaceNavigationPolicy.shouldFitBounds(null), isFalse);
      expect(
        WorldPlaceNavigationPolicy.shouldFitBounds(
          const WorldPlaceBounds(
            south: 41.0082,
            west: 28.9784,
            north: 41.0082,
            east: 28.9784,
          ),
        ),
        isFalse,
      );
      expect(
        WorldPlaceNavigationPolicy.shouldFitBounds(
          const WorldPlaceBounds(
            south: 41.0082,
            west: 28.9784,
            north: 41.0083,
            east: 28.9785,
          ),
        ),
        isFalse,
      );
    });

    test('recognizes useful bounds that cross the antimeridian', () {
      expect(
        WorldPlaceNavigationPolicy.shouldFitBounds(
          const WorldPlaceBounds(
            south: -10,
            west: 179.6,
            north: 10,
            east: -179.6,
          ),
        ),
        isTrue,
      );
    });
  });
}
