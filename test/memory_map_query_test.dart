import 'package:benapp/features/memories/domain/memory_map_query.dart';
import 'package:benapp/features/memories/domain/memory_map_density.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MemoryMapDensityVisualPolicy', () {
    test('keeps density glows within a compact screen footprint', () {
      for (final zoom in [0.0, 3.0, 7.5, 10.0, 13.5]) {
        for (final count in [1, 2, 10, 100, 10000]) {
          final diameter = MemoryMapDensityVisualPolicy.diameterFor(
            count: count,
            zoom: zoom,
          );
          expect(diameter, greaterThanOrEqualTo(
            MemoryMapDensityVisualPolicy.minimumDiameter,
          ));
          expect(diameter, lessThanOrEqualTo(
            MemoryMapDensityVisualPolicy.maximumDiameter,
          ));
        }
      }
    });

    test('increases gently with zoom and cell count', () {
      final lowZoom = MemoryMapDensityVisualPolicy.diameterFor(
        count: 10,
        zoom: 3,
      );
      final highZoom = MemoryMapDensityVisualPolicy.diameterFor(
        count: 10,
        zoom: 12,
      );
      final lowCount = MemoryMapDensityVisualPolicy.diameterFor(
        count: 2,
        zoom: 9,
      );
      final highCount = MemoryMapDensityVisualPolicy.diameterFor(
        count: 100,
        zoom: 9,
      );

      expect(highZoom, greaterThan(lowZoom));
      expect(highCount, greaterThan(lowCount));
    });

    test('caps very dense cells instead of letting them cover nearby pins', () {
      final moderate = MemoryMapDensityVisualPolicy.diameterFor(
        count: 100,
        zoom: 13.5,
      );
      final extreme = MemoryMapDensityVisualPolicy.diameterFor(
        count: 1000000000,
        zoom: 13.5,
      );

      expect(moderate, MemoryMapDensityVisualPolicy.maximumDiameter);
      expect(extreme, MemoryMapDensityVisualPolicy.maximumDiameter);
    });

    test('uses a safe fallback for non-finite zoom and rejects empty cells', () {
      expect(
        MemoryMapDensityVisualPolicy.diameterFor(
          count: 3,
          zoom: double.nan,
        ),
        MemoryMapDensityVisualPolicy.diameterFor(count: 3, zoom: 0),
      );
      expect(
        () => MemoryMapDensityVisualPolicy.diameterFor(count: 0, zoom: 8),
        throwsArgumentError,
      );
    });
  });

  group('MemoryMapBounds', () {
    test('serializes a regular viewport with stable coordinate precision', () {
      final bounds = MemoryMapBounds(
        south: 40.98765432,
        west: 28.91234567,
        north: 41.12345678,
        east: 29.12345678,
      );

      expect(bounds.crossesAntimeridian, isFalse);
      expect(bounds.toQueryParameters(), {
        'south': '40.987654',
        'west': '28.912346',
        'north': '41.123457',
        'east': '29.123457',
      });
    });

    test('preserves antimeridian crossing bounds', () {
      final bounds = MemoryMapBounds(
        south: -10,
        west: 170,
        north: 10,
        east: -170,
      );

      expect(bounds.crossesAntimeridian, isTrue);
      expect(bounds.toQueryParameters()['west'], '170.000000');
      expect(bounds.toQueryParameters()['east'], '-170.000000');
    });

    test('rejects invalid or non-finite rectangles', () {
      expect(
        () => MemoryMapBounds(
          south: 42,
          west: 28,
          north: 41,
          east: 30,
        ),
        throwsArgumentError,
      );
      expect(
        () => MemoryMapBounds(
          south: -91,
          west: 28,
          north: 41,
          east: 30,
        ),
        throwsArgumentError,
      );
      expect(
        () => MemoryMapBounds(
          south: 40,
          west: double.nan,
          north: 41,
          east: 30,
        ),
        throwsArgumentError,
      );
    });
  });
}
