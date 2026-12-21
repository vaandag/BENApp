import 'package:benapp/features/world/domain/world_place_context_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WorldPlaceContextPolicy', () {
    test('returns nearby records nearest-first and respects the result limit', () {
      final records = [
        const WorldPlaceContextPoint(
          value: 'far',
          latitude: 41.0100,
          longitude: 28.9784,
        ),
        const WorldPlaceContextPoint(
          value: 'near',
          latitude: 41.0002,
          longitude: 28.9784,
        ),
        const WorldPlaceContextPoint(
          value: 'middle',
          latitude: 41.0010,
          longitude: 28.9784,
        ),
      ];

      expect(
        WorldPlaceContextPolicy.nearest<String>(
          points: records,
          latitude: 41.0,
          longitude: 28.9784,
          radiusMeters: 500,
          limit: 2,
        ),
        ['near', 'middle'],
      );
    });

    test('builds a compact query extent around a place', () {
      final bounds = WorldPlaceContextPolicy.boundsAround(
        latitude: 41.0082,
        longitude: 28.9784,
        radiusMeters: 700,
      );

      expect(bounds, isNotNull);
      expect(bounds!.south, lessThan(41.0082));
      expect(bounds.north, greaterThan(41.0082));
      expect(bounds.west, lessThan(28.9784));
      expect(bounds.east, greaterThan(28.9784));
      expect(bounds.crossesAntimeridian, isFalse);
    });

    test('wraps query bounds at the antimeridian', () {
      final bounds = WorldPlaceContextPolicy.boundsAround(
        latitude: 0,
        longitude: 179.999,
        radiusMeters: 700,
      );

      expect(bounds, isNotNull);
      expect(bounds!.crossesAntimeridian, isTrue);
      expect(bounds.west, greaterThan(179));
      expect(bounds.east, lessThan(-179));
    });

    test('rejects invalid place centers and non-positive query radii', () {
      expect(
        WorldPlaceContextPolicy.boundsAround(
          latitude: double.nan,
          longitude: 28.9784,
        ),
        isNull,
      );
      expect(
        WorldPlaceContextPolicy.boundsAround(
          latitude: 41,
          longitude: 28.9784,
          radiusMeters: 0,
        ),
        isNull,
      );
    });

    test('handles the antimeridian when measuring distance', () {
      final distance = WorldPlaceContextPolicy.distanceMeters(
        0,
        179.999,
        0,
        -179.999,
      );

      expect(distance, lessThan(250));
    });

    test('ignores malformed coordinates and rejects invalid search centers', () {
      const points = [
        WorldPlaceContextPoint(
          value: 'bad',
          latitude: double.nan,
          longitude: 28.9784,
        ),
        WorldPlaceContextPoint(
          value: 'out-of-range',
          latitude: 95,
          longitude: 28.9784,
        ),
      ];

      expect(
        WorldPlaceContextPolicy.nearest<String>(
          points: points,
          latitude: 41.0,
          longitude: 28.9784,
        ),
        isEmpty,
      );
      expect(
        WorldPlaceContextPolicy.nearest<String>(
          points: points,
          latitude: double.nan,
          longitude: 28.9784,
        ),
        isEmpty,
      );
    });

    test('returns no records for invalid radius or empty result limits', () {
      const point = WorldPlaceContextPoint(
        value: 'near',
        latitude: 41.0,
        longitude: 28.9784,
      );

      expect(
        WorldPlaceContextPolicy.nearest<String>(
          points: [point],
          latitude: 41.0,
          longitude: 28.9784,
          radiusMeters: -1,
        ),
        isEmpty,
      );
      expect(
        WorldPlaceContextPolicy.nearest<String>(
          points: [point],
          latitude: 41.0,
          longitude: 28.9784,
          limit: 0,
        ),
        isEmpty,
      );
    });
  });
}
