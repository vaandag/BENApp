import 'package:benapp/features/world/domain/map_cluster_projection.dart';
import 'package:benapp/features/world/domain/map_overlay_layout.dart';
import 'package:benapp/features/world/domain/world_map_cluster_projection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Map memory cluster interaction policy', () {
    test('zooms on tap for public clusters with distinct locations', () {
      expect(
        MapMemoryClusterInteractionPolicy.shouldZoomOnTap(
          isCluster: true,
          isProfilePreview: false,
          hasDistinctLocations: true,
        ),
        isTrue,
      );
    });

    test('opens the gallery for co-located, single and personal-preview pins', () {
      expect(
        MapMemoryClusterInteractionPolicy.shouldZoomOnTap(
          isCluster: true,
          isProfilePreview: false,
          hasDistinctLocations: false,
        ),
        isFalse,
      );
      expect(
        MapMemoryClusterInteractionPolicy.shouldZoomOnTap(
          isCluster: false,
          isProfilePreview: false,
          hasDistinctLocations: true,
        ),
        isFalse,
      );
      expect(
        MapMemoryClusterInteractionPolicy.shouldZoomOnTap(
          isCluster: true,
          isProfilePreview: true,
          hasDistinctLocations: true,
        ),
        isFalse,
      );
    });
  });

  group('Map layer clustering policy', () {
    test('keeps sponsored pins separate while organic layers may cluster', () {
      expect(WorldMapClusterLayerPolicy.canCluster(WorldMapOverlayKind.sponsored),isFalse);
      expect(WorldMapClusterLayerPolicy.canCluster(WorldMapOverlayKind.memory),isTrue);
      expect(WorldMapClusterLayerPolicy.canCluster(WorldMapOverlayKind.place),isTrue);
    });
  });
  group('MapClusterProjection', () {
    test('switches to individual pins at detail zoom', () {
      expect(MapClusterProjection.shouldShowIndividualPins(14.99),isFalse);
      expect(MapClusterProjection.shouldShowIndividualPins(15),isTrue);
      expect(MapClusterProjection.shouldShowIndividualPins(double.nan),isFalse);
    });
    test('groups nearby projected memories by connected screen distance', () {
      final clusters = MapClusterProjection.cluster<String>(
        const [
          MapProjectedPoint(value: 'A', x: 10, y: 10),
          MapProjectedPoint(value: 'B', x: 60, y: 10),
          MapProjectedPoint(value: 'C', x: 110, y: 10),
          MapProjectedPoint(value: 'D', x: 320, y: 10),
        ],
        radius: 55,
      );

      expect(clusters, hasLength(2));
      final grouped = clusters
          .map((cluster) => cluster.values.toSet())
          .toList(growable: false);
      expect(
        grouped.any((values) =>
            values.length == 3 && values.containsAll(['A', 'B', 'C'])),
        isTrue,
      );
      expect(
        grouped.any((values) => values.length == 1 && values.contains('D')),
        isTrue,
      );
      final mainCluster = clusters.singleWhere((cluster) => cluster.isCluster);
      expect(mainCluster.centerX, 60);
      expect(mainCluster.centerY, 10);
    });

    test('groups points exactly on the radius boundary, including negative coordinates', () {
      final clusters = MapClusterProjection.cluster<String>(
        const [
          MapProjectedPoint(value: 'west', x: -55, y: -10),
          MapProjectedPoint(value: 'east', x: 0, y: -10),
          MapProjectedPoint(value: 'far', x: 55.001, y: -10),
        ],
        radius: 55,
      );

      expect(clusters, hasLength(2));
      expect(
        clusters.expand((cluster) => cluster.values).toSet(),
        {'west', 'east', 'far'},
      );
      expect(
        clusters.singleWhere((cluster) => cluster.isCluster).values,
        containsAll(['west', 'east']),
      );
    });

    test('filters non-finite screen projections without changing valid values', () {
      final clusters = MapClusterProjection.cluster<int>(
        const [
          MapProjectedPoint(value: 1, x: 5, y: 5),
          MapProjectedPoint(value: 2, x: double.nan, y: 5),
          MapProjectedPoint(value: 3, x: 150, y: 150),
        ],
        radius: 40,
      );

      expect(clusters, hasLength(2));
      expect(clusters.expand((cluster) => cluster.values).toSet(), {1, 3});
    });

    test('tightens cluster radius smoothly as the camera zooms in', () {
      expect(
        MapClusterProjection.radiusForZoom(12),
        greaterThan(MapClusterProjection.radiusForZoom(15)),
      );
      expect(
        MapClusterProjection.radiusForZoom(15),
        greaterThan(MapClusterProjection.radiusForZoom(18)),
      );
      expect(MapClusterProjection.radiusForZoom(13.999), closeTo(78, .02));
      expect(MapClusterProjection.radiusForZoom(14), 78);
      expect(MapClusterProjection.radiusForZoom(14.001), lessThan(78));
      expect(MapClusterProjection.radiusForZoom(16), 62);
      expect(MapClusterProjection.radiusForZoom(18), 46);

      var previous = MapClusterProjection.radiusForZoom(12);
      for (var step = 1; step <= 24; step++) {
        final zoom = 12 + step * .25;
        final radius = MapClusterProjection.radiusForZoom(zoom);
        expect(radius, lessThanOrEqualTo(previous));
        previous = radius;
      }
    });


    test('keeps distant points separate while merging dense nearby groups', () {
      final points = <MapProjectedPoint<int>>[
        for (var i = 0; i < 40; i++)
          MapProjectedPoint(value: i, x: 100 + (i % 5) * 3, y: 100 + (i ~/ 5) * 3),
        const MapProjectedPoint(value: 100, x: 520, y: 520),
        const MapProjectedPoint(value: 101, x: 525, y: 522),
      ];
      final clusters = MapClusterProjection.cluster<int>(
        points,
        radius: 32,
      );

      expect(clusters, hasLength(2));
      final dense = clusters.singleWhere((cluster) => cluster.values.length == 40);
      expect(dense.centerX, greaterThan(100));
      expect(dense.centerX, lessThan(115));
      expect(dense.centerY, greaterThan(100));
      expect(dense.centerY, lessThan(125));
      expect(
        clusters.singleWhere((cluster) => cluster.values.contains(100)).values,
        containsAll([100, 101]),
      );
      expect(clusters.expand((cluster) => cluster.values).toSet(), hasLength(42));
    });

    test('retains dense co-located memory markers in one cluster', () {
      final clusters = MapClusterProjection.cluster<int>(
        List.generate(
          400,
          (index) => MapProjectedPoint(
            value: index,
            x: 240,
            y: 180,
          ),
        ),
        radius: 46,
      );

      expect(clusters, hasLength(1));
      expect(clusters.single.values, hasLength(400));
      expect(clusters.single.centerX, 240);
      expect(clusters.single.centerY, 180);
      expect(
        clusters.single.values.toSet(),
        Set<int>.from(List<int>.generate(400, (index) => index)),
      );
    });

    test('does not lose any item when the input order is reversed', () {
      final points = [
        for (var i = 0; i < 90; i++)
          MapProjectedPoint(value: i, x: (i % 10) * 18.0, y: (i ~/ 10) * 18.0),
      ];
      final forward = MapClusterProjection.cluster<int>(points, radius: 24);
      final reversed = MapClusterProjection.cluster<int>(
        points.reversed,
        radius: 24,
      );

      expect(forward.expand((cluster) => cluster.values).toSet(), hasLength(90));
      expect(reversed.expand((cluster) => cluster.values).toSet(), hasLength(90));
      String canonicalGroup(MapProjectedCluster<int> cluster) {
        final sorted = cluster.values.toList()..sort();
        return sorted.join(',');
      }

      final forwardGroups = forward.map(canonicalGroup).toSet();
      final reversedGroups = reversed.map(canonicalGroup).toSet();
      expect(reversedGroups, forwardGroups);
    });

    test('declutters preview cards using their rendered footprint', () {
      final original = [
        const MapProjectedCluster<String>(
          values: ['A'],
          centerX: 100,
          centerY: 100,
        ),
        const MapProjectedCluster<String>(
          values: ['B'],
          centerX: 180,
          centerY: 100,
        ),
        const MapProjectedCluster<String>(
          values: ['C'],
          centerX: 360,
          centerY: 100,
        ),
      ];

      final safe = MapClusterProjection.declutter(
        original,
        singleHalfWidth: 46,
        singleHalfHeight: 53,
        clusterHalfWidth: 35,
        clusterHalfHeight: 35,
        spacing: 8,
      );

      expect(safe, hasLength(2));
      expect(safe.expand((cluster) => cluster.values).toSet(), {'A', 'B', 'C'});
      final merged = safe.singleWhere((cluster) => cluster.isCluster);
      expect(merged.values.toSet(), {'A', 'B'});
      expect(merged.centerX, 140);
      expect(merged.centerY, 100);
    });

    test('declutters collisions across negative and positive spatial cells', () {
      final safe = MapClusterProjection.declutter(
        const [
          MapProjectedCluster<String>(
            values: ['west-a'],
            centerX: -51,
            centerY: -57,
          ),
          MapProjectedCluster<String>(
            values: ['west-b'],
            centerX: 48,
            centerY: -57,
          ),
          MapProjectedCluster<String>(
            values: ['east-a'],
            centerX: 410,
            centerY: 410,
          ),
          MapProjectedCluster<String>(
            values: ['east-b'],
            centerX: 500,
            centerY: 410,
          ),
        ],
        singleHalfWidth: 46,
        singleHalfHeight: 53,
        clusterHalfWidth: 35,
        clusterHalfHeight: 35,
      );

      expect(safe, hasLength(2));
      final groups = safe.map((cluster) => cluster.values.toSet()).toSet();
      expect(groups, {
        {'west-a', 'west-b'},
        {'east-a', 'east-b'},
      });
    });

    test('rechecks collisions after a merge moves the cluster center', () {
      final input = [
        const MapProjectedCluster<int>(values: [1], centerX: 0, centerY: 0),
        const MapProjectedCluster<int>(values: [2], centerX: 80, centerY: 0),
        const MapProjectedCluster<int>(values: [3], centerX: 155, centerY: 0),
      ];

      final safe = MapClusterProjection.declutter(
        input,
        singleHalfWidth: 46,
        singleHalfHeight: 53,
        clusterHalfWidth: 35,
        clusterHalfHeight: 35,
        spacing: 8,
      );

      expect(safe, hasLength(1));
      expect(safe.single.values.toSet(), {1, 2, 3});
    });

    test('does not merge cards separated outside the vertical collision range', () {
      final safe = MapClusterProjection.declutter(
        const [
          MapProjectedCluster<int>(values: [1], centerX: 100, centerY: 100),
          MapProjectedCluster<int>(values: [2], centerX: 100, centerY: 230),
        ],
        singleHalfWidth: 46,
        singleHalfHeight: 53,
        clusterHalfWidth: 35,
        clusterHalfHeight: 35,
      );

      expect(safe, hasLength(2));
    });

    test('rejects invalid declutter dimensions', () {
      expect(
        () => MapClusterProjection.declutter<int>(
          const [],
          singleHalfWidth: 0,
          singleHalfHeight: 53,
          clusterHalfWidth: 35,
          clusterHalfHeight: 35,
        ),
        throwsArgumentError,
      );
    });

    test('keeps nearby cluster camera targets together across the date line', () {
      final target = MapClusterCameraTarget.fromCoordinates(const [
        MapClusterCoordinate(latitude: 10.0, longitude: 179.999),
        MapClusterCoordinate(latitude: 10.002, longitude: -179.999),
      ]);

      expect(target, isNotNull);
      expect(target!.latitude, closeTo(10.001, 0.000001));
      expect(target.longitude.abs(), closeTo(180, 0.001));
      expect(target.longitudeSpan, closeTo(0.002, 0.000001));
      expect(target.isEffectivelySameLocation, isFalse);
    });

    test('normalizes ordinary cluster longitudes and detects a single location', () {
      final target = MapClusterCameraTarget.fromCoordinates(const [
        MapClusterCoordinate(latitude: 41.0, longitude: 29.0),
        MapClusterCoordinate(latitude: 41.0, longitude: 29.0),
      ]);

      expect(target, isNotNull);
      expect(target!.latitude, 41);
      expect(target.longitude, 29);
      expect(target.isEffectivelySameLocation, isTrue);
    });

    test('ignores invalid coordinates and returns null when none remain', () {
      final target = MapClusterCameraTarget.fromCoordinates(const [
        MapClusterCoordinate(latitude: double.nan, longitude: 29),
        MapClusterCoordinate(latitude: 95, longitude: 29),
        MapClusterCoordinate(latitude: 41, longitude: 190),
      ]);

      expect(target, isNull);
    });

    test('builds a padded local query rectangle for a cluster in Istanbul', () {
      final target = MapClusterCameraTarget.fromCoordinates(const [
        MapClusterCoordinate(latitude: 41.0, longitude: 29.0),
        MapClusterCoordinate(latitude: 41.001, longitude: 29.002),
      ])!;

      final bounds = target.paddedBounds;
      expect(bounds.south, lessThan(41.0));
      expect(bounds.north, greaterThan(41.001));
      expect(bounds.west, lessThan(29.0));
      expect(bounds.east, greaterThan(29.002));
      expect(bounds.crossesAntimeridian, isFalse);
    });

    test('keeps a selected cluster query bounded across the antimeridian', () {
      final target = MapClusterCameraTarget.fromCoordinates(const [
        MapClusterCoordinate(latitude: 10.0, longitude: 179.999),
        MapClusterCoordinate(latitude: 10.002, longitude: -179.999),
      ])!;

      final bounds = target.paddedBounds;
      expect(bounds.west, greaterThan(179));
      expect(bounds.east, lessThan(-179));
      expect(bounds.crossesAntimeridian, isTrue);
      expect(bounds.south, lessThan(10.0));
      expect(bounds.north, greaterThan(10.002));
    });

    test('keeps the query box within valid latitude limits near the poles', () {
      final target = MapClusterCameraTarget.fromCoordinates(const [
        MapClusterCoordinate(latitude: 89.9998, longitude: 10.0),
        MapClusterCoordinate(latitude: 89.9999, longitude: 10.001),
      ])!;

      final bounds = target.paddedBounds;
      expect(bounds.south, greaterThanOrEqualTo(-90));
      expect(bounds.north, lessThanOrEqualTo(90));
      expect(bounds.south, lessThan(bounds.north));
    });

    test('falls back to the selected cluster when the server page is empty', () {
      expect(
        MapClusterGalleryPolicy.shouldUseLocalFallback(
          serverItemCount: 0,
          localItemCount: 4,
        ),
        isTrue,
      );
      expect(
        MapClusterGalleryPolicy.shouldUseLocalFallback(
          serverItemCount: 2,
          localItemCount: 4,
        ),
        isFalse,
      );
      expect(
        MapClusterGalleryPolicy.shouldUseLocalFallback(
          serverItemCount: 0,
          localItemCount: 0,
        ),
        isFalse,
      );
    });

    test('summarizes a mixed cluster without losing its Story and memory counts', () {
      final summary = MapClusterComposition.fromStoryFlags(
        const [true, false, true, false, false, true],
      );

      expect(summary.totalCount, 6);
      expect(summary.storyCount, 3);
      expect(summary.permanentMemoryCount, 3);
      expect(summary.isMixed, isTrue);
      expect(summary.storyShare, .5);
      expect(summary.permanentMemoryShare, .5);
      expect(
        summary.accessibilityLabel,
        '6 anı: 3 Story ve 3 Kalıcı Anı',
      );
    });

    test('identifies single-kind clusters for clear map labels', () {
      final stories = MapClusterComposition.fromStoryFlags(
        const [true, true, true],
      );
      final memories = MapClusterComposition.fromStoryFlags(
        const [false, false],
      );

      expect(stories.isMixed, isFalse);
      expect(stories.accessibilityLabel, '3 Story');
      expect(memories.isMixed, isFalse);
      expect(memories.accessibilityLabel, '2 Kalıcı Anı');
    });

    test('handles an empty cluster summary safely', () {
      final summary = MapClusterComposition.fromStoryFlags(const []);

      expect(summary.totalCount, 0);
      expect(summary.accessibilityLabel, 'Boş harita kümesi');
      expect(summary.storyShare, 0);
      expect(summary.permanentMemoryShare, 0);
    });

    test('rejects an invalid cluster radius', () {
      expect(
        () => MapClusterProjection.cluster<int>(const [], radius: 0),
        throwsArgumentError,
      );
    });
  });
}
