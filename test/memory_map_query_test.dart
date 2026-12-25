import 'package:benapp/features/memories/domain/memory_map_query.dart';
import 'package:benapp/features/memories/domain/memory_map_density.dart';
import 'package:benapp/features/world/domain/world_map_zoom_level_policy.dart';
import 'package:benapp/models/memory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WorldMapZoomLevelPolicy', () {
    test('overlaps fading city density with clusters before street pins', () {
      expect(WorldMapZoomLevelPolicy.memoryDensityOpacity(12.8), 1);
      expect(
        WorldMapZoomLevelPolicy.memoryDensityOpacity(13.525),
        closeTo(0.5, 0.001),
      );
      expect(WorldMapZoomLevelPolicy.memoryDensityOpacity(14.25), 0);

      expect(WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(13.5), isTrue);
      expect(WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(14.25), isTrue);
      expect(WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(14.251), isFalse);

      expect(WorldMapZoomLevelPolicy.shouldProjectMemoryClusters(13.5), isFalse);
      expect(WorldMapZoomLevelPolicy.shouldProjectMemoryClusters(13.501), isTrue);
      expect(
        WorldMapZoomLevelPolicy.shouldShowIndividualMemoryPins(14.99),
        isFalse,
      );
      expect(
        WorldMapZoomLevelPolicy.shouldShowIndividualMemoryPins(15),
        isTrue,
      );
    });

    test('does not expose map layers for non-finite zoom values', () {
      expect(WorldMapZoomLevelPolicy.shouldLoadMemoryDensity(double.nan), isFalse);
      expect(
        WorldMapZoomLevelPolicy.shouldProjectMemoryClusters(double.infinity),
        isFalse,
      );
      expect(
        WorldMapZoomLevelPolicy.shouldShowIndividualMemoryPins(double.nan),
        isFalse,
      );
      expect(WorldMapZoomLevelPolicy.memoryDensityOpacity(double.nan), 0);
    });
  });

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


  group('MemoryMapDensityFallbackBuilder', () {
    test('creates immediate cells from visible post memories only', () {
      final now = DateTime.utc(2026, 12, 25);
      final memories = [
        Memory(
          id: '1',
          type: MemoryType.photo,
          latitude: 41.010,
          longitude: 29.010,
          createdAt: now,
        ),
        Memory(
          id: '2',
          type: MemoryType.text,
          latitude: 41.011,
          longitude: 29.011,
          createdAt: now,
        ),
        Memory(
          id: '3',
          type: MemoryType.video,
          latitude: 41.210,
          longitude: 29.210,
          createdAt: now,
        ),
        Memory(
          id: '4',
          type: MemoryType.text,
          latitude: 41.012,
          longitude: 29.012,
          entryFormat: 'journal',
          createdAt: now,
        ),
        Memory(
          id: '5',
          type: MemoryType.text,
          latitude: 41.013,
          longitude: 29.013,
          postType: 'story',
          expiresAt: now.subtract(const Duration(minutes: 1)),
          createdAt: now,
        ),
        Memory(
          id: '6',
          type: MemoryType.text,
          createdAt: now,
        ),
      ];

      final cells = MemoryMapDensityFallbackBuilder.build(
        memories,
        cellSize: 0.05,
      );

      expect(cells, hasLength(2));
      expect(cells.first.count, 2);
      expect(cells.fold<int>(0, (sum, cell) => sum + cell.count), 3);
    });

    test('bounds fallback cell count and rejects invalid parameters', () {
      final now = DateTime.utc(2026, 12, 25);
      final memories = List<Memory>.generate(
        8,
        (index) => Memory(
          id: '$index',
          type: MemoryType.text,
          latitude: 41 + index * 0.1,
          longitude: 29 + index * 0.1,
          createdAt: now,
        ),
      );

      expect(
        MemoryMapDensityFallbackBuilder.build(
          memories,
          cellSize: 0.05,
          limit: 3,
        ),
        hasLength(3),
      );
      expect(
        () => MemoryMapDensityFallbackBuilder.build(
          memories,
          cellSize: 0,
        ),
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
