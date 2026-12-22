import 'package:benapp/features/world/domain/world_map_projection_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WorldMapGeoCoordinate', () {
    test('parses numeric API values and preserves exact coordinates', () {
      final point = WorldMapGeoCoordinate.tryParse('41.0082', 28.9784);
      expect(point, isNotNull);
      expect(point!.latitude, 41.0082);
      expect(point.longitude, 28.9784);
    });

    test('accepts valid geographic boundary coordinates', () {
      expect(WorldMapGeoCoordinate.tryParse(-90, -180), isNotNull);
      expect(WorldMapGeoCoordinate.tryParse(90, 180), isNotNull);
    });

    test('rejects missing, malformed and non-finite values', () {
      expect(WorldMapGeoCoordinate.tryParse(null, 28.9), isNull);
      expect(WorldMapGeoCoordinate.tryParse('invalid', 28.9), isNull);
      expect(WorldMapGeoCoordinate.tryParse(double.nan, 28.9), isNull);
      expect(WorldMapGeoCoordinate.tryParse(41, double.infinity), isNull);
    });

    test('rejects coordinates outside geographic bounds', () {
      expect(WorldMapGeoCoordinate.tryParse(90.0001, 0), isNull);
      expect(WorldMapGeoCoordinate.tryParse(-90.0001, 0), isNull);
      expect(WorldMapGeoCoordinate.tryParse(0, 180.0001), isNull);
      expect(WorldMapGeoCoordinate.tryParse(0, -180.0001), isNull);
    });
  });

  group('WorldMapProjectedPointPolicy', () {
    test('keeps viewport-buffer edges inclusive', () {
      expect(WorldMapProjectedPointPolicy.isWithinViewportBuffer(-120, -140), isTrue);
      expect(WorldMapProjectedPointPolicy.isWithinViewportBuffer(2200, 3200), isTrue);
    });

    test('rejects points outside the viewport buffer', () {
      expect(WorldMapProjectedPointPolicy.isWithinViewportBuffer(-120.01, 0), isFalse);
      expect(WorldMapProjectedPointPolicy.isWithinViewportBuffer(2200.01, 0), isFalse);
      expect(WorldMapProjectedPointPolicy.isWithinViewportBuffer(0, -140.01), isFalse);
      expect(WorldMapProjectedPointPolicy.isWithinViewportBuffer(0, 3200.01), isFalse);
    });

    test('rejects non-finite screen points', () {
      expect(WorldMapProjectedPointPolicy.isWithinViewportBuffer(double.nan, 100), isFalse);
      expect(WorldMapProjectedPointPolicy.isWithinViewportBuffer(100, double.infinity), isFalse);
    });
  });
}
