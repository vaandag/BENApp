import 'package:benapp/features/world/domain/map_overlay_layout.dart';
import 'package:benapp/features/world/domain/world_map_cluster_projection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WorldMapClusterNavigationPolicy', () {
    test('zooms into spatially spread clusters before listing their content', () {
      expect(
        WorldMapClusterNavigationPolicy.shouldZoomIn(
          currentZoom: 14,
          screenSpread: 25.9,
        ),
        isFalse,
      );
      expect(
        WorldMapClusterNavigationPolicy.shouldZoomIn(
          currentZoom: 14,
          screenSpread: 26,
        ),
        isTrue,
      );
      expect(
        WorldMapClusterNavigationPolicy.shouldZoomIn(
          currentZoom: 20,
          screenSpread: 80,
        ),
        isFalse,
      );
      expect(
        WorldMapClusterNavigationPolicy.shouldZoomIn(
          currentZoom: double.nan,
          screenSpread: 80,
        ),
        isFalse,
      );
    });

    test('increases zoom with cluster spread and respects the street-level cap', () {
      final small = WorldMapClusterNavigationPolicy.targetZoom(
        currentZoom: 14,
        screenSpread: 26,
      );
      final large = WorldMapClusterNavigationPolicy.targetZoom(
        currentZoom: 14,
        screenSpread: 146,
      );
      expect(small, closeTo(16.35, .001));
      expect(large, closeTo(16.95, .001));
      expect(
        WorldMapClusterNavigationPolicy.targetZoom(
          currentZoom: 19.7,
          screenSpread: 146,
        ),
        20,
      );
      expect(
        WorldMapClusterNavigationPolicy.targetZoom(
          currentZoom: 21,
          screenSpread: 146,
        ),
        20,
      );
    });

    test('measures screen spread consistently for memories and events', () {
      expect(
        WorldMapClusterNavigationPolicy.screenSpread(
          const [(0.0, 0.0), (30.0, 40.0)],
        ),
        50,
      );
      expect(
        WorldMapClusterNavigationPolicy.screenSpread(
          const [(12.0, 18.0), (12.0, 18.0)],
        ),
        0,
      );
      expect(
        WorldMapClusterNavigationPolicy.screenSpread(
          const [(12.0, 18.0), (double.nan, 4.0)],
        ),
        0,
      );
      expect(
        WorldMapClusterNavigationPolicy.screenSpread(const []),
        0,
      );
    });

    test('rejects invalid zoom and spread inputs', () {
      expect(
        () => WorldMapClusterNavigationPolicy.targetZoom(
          currentZoom: double.nan,
          screenSpread: 40,
        ),
        throwsArgumentError,
      );
      expect(
        () => WorldMapClusterNavigationPolicy.targetZoom(
          currentZoom: 14,
          screenSpread: -1,
        ),
        throwsArgumentError,
      );
    });
  });

  group('WorldMapClusterProjection', () {
    test('keeps density and sponsored placements out of actionable clusters', () {
      expect(
        WorldMapClusterLayerPolicy.canCluster(WorldMapOverlayKind.memory),
        isTrue,
      );
      expect(
        WorldMapClusterLayerPolicy.canCluster(WorldMapOverlayKind.communityEvent),
        isTrue,
      );
      expect(
        WorldMapClusterLayerPolicy.canCluster(WorldMapOverlayKind.place),
        isTrue,
      );
      expect(
        WorldMapClusterLayerPolicy.canCluster(WorldMapOverlayKind.sponsored),
        isFalse,
      );
      expect(
        WorldMapClusterLayerPolicy.canCluster(WorldMapOverlayKind.density),
        isFalse,
      );
    });

    test('combines different content layers and exposes their composition', () {
      final clusters = WorldMapClusterProjection.cluster<String>(
        const [
          WorldMapClusterPoint(
            key: 'memory:1',
            kind: WorldMapOverlayKind.memory,
            value: 'memory',
            x: 100,
            y: 100,
          ),
          WorldMapClusterPoint(
            key: 'sponsored:2',
            kind: WorldMapOverlayKind.sponsored,
            value: 'sponsored',
            x: 128,
            y: 100,
          ),
          WorldMapClusterPoint(
            key: 'place:3',
            kind: WorldMapOverlayKind.place,
            value: 'place',
            x: 114,
            y: 120,
          ),
          WorldMapClusterPoint(
            key: 'event:4',
            kind: WorldMapOverlayKind.communityEvent,
            value: 'event',
            x: 400,
            y: 400,
          ),
        ],
        radius: 40,
      );

      expect(clusters, hasLength(2));
      final mixed = clusters.singleWhere((cluster) => cluster.isCluster);
      expect(mixed.count, 3);
      expect(mixed.composition.totalCount, 3);
      expect(mixed.composition.isMixed, isTrue);
      expect(mixed.composition.countFor(WorldMapOverlayKind.memory), 1);
      expect(mixed.composition.countFor(WorldMapOverlayKind.sponsored), 1);
      expect(mixed.composition.countFor(WorldMapOverlayKind.place), 1);
      expect(
        mixed.composition.accessibilityLabel,
        '1 anı, 1 reklam, 1 mekân',
      );
      expect(mixed.centerX, closeTo(114, .001));
      expect(mixed.centerY, closeTo(106.667, .01));
    });

    test('preserves aggregated counts when an existing marker is itself a cluster', () {
      final clusters = WorldMapClusterProjection.cluster<String>(
        const [
          WorldMapClusterPoint(
            key: 'memory-cluster',
            kind: WorldMapOverlayKind.memory,
            value: 'memories',
            x: 100,
            y: 100,
            itemCount: 12,
          ),
          WorldMapClusterPoint(
            key: 'event-cluster',
            kind: WorldMapOverlayKind.communityEvent,
            value: 'events',
            x: 120,
            y: 110,
            itemCount: 3,
          ),
        ],
        radius: 40,
      );

      expect(clusters, hasLength(1));
      expect(clusters.single.count, 2);
      expect(clusters.single.composition.totalCount, 15);
      expect(clusters.single.composition.countFor(WorldMapOverlayKind.memory), 12);
      expect(
        clusters.single.composition.countFor(WorldMapOverlayKind.communityEvent),
        3,
      );
    });

    test('uses connected components and is independent of input order', () {
      final points = [
        for (var index = 0; index < 12; index++)
          WorldMapClusterPoint<int>(
            key: 'memory:$index',
            kind: WorldMapOverlayKind.memory,
            value: index,
            x: index * 20.0,
            y: 20,
          ),
        const WorldMapClusterPoint(
          key: 'place:far',
          kind: WorldMapOverlayKind.place,
          value: 99,
          x: 600,
          y: 600,
        ),
      ];

      final forward = WorldMapClusterProjection.cluster<int>(
        points,
        radius: 22,
      );
      final reversed = WorldMapClusterProjection.cluster<int>(
        points.reversed,
        radius: 22,
      );

      String canonical(WorldMapCluster<int> cluster) =>
          cluster.points.map((point) => point.key).join(',');
      expect(forward.map(canonical).toList(), reversed.map(canonical).toList());
      expect(forward.first.count, 12);
      expect(forward.last.count, 1);
      expect(
        forward.expand((cluster) => cluster.points).map((point) => point.value).toSet(),
        {...List<int>.generate(12, (index) => index), 99},
      );
    });

    test('retains every finite item once and ignores invalid projections', () {
      final result = WorldMapClusterProjection.cluster<int>(
        const [
          WorldMapClusterPoint(
            key: 'valid:a',
            kind: WorldMapOverlayKind.memory,
            value: 1,
            x: 10,
            y: 20,
          ),
          WorldMapClusterPoint(
            key: 'invalid',
            kind: WorldMapOverlayKind.place,
            value: 2,
            x: double.nan,
            y: 20,
          ),
          WorldMapClusterPoint(
            key: 'valid:b',
            kind: WorldMapOverlayKind.communityEvent,
            value: 3,
            x: 200,
            y: 300,
          ),
        ],
        radius: 24,
      );

      expect(result, hasLength(2));
      expect(
        result.expand((cluster) => cluster.points).map((point) => point.value),
        [1, 3],
      );
    });

    test('tightens the radius as the map zooms in', () {
      expect(WorldMapClusterProjection.radiusForZoom(12), 104);
      expect(WorldMapClusterProjection.radiusForZoom(14), 78);
      expect(WorldMapClusterProjection.radiusForZoom(16), 62);
      expect(WorldMapClusterProjection.radiusForZoom(18), 46);
      expect(
        WorldMapClusterProjection.radiusForZoom(13),
        greaterThan(WorldMapClusterProjection.radiusForZoom(17)),
      );
      expect(
        WorldMapClusterProjection.radiusForZoom(double.nan),
        82,
      );
    });

    test('rejects invalid radius and missing stable item keys', () {
      expect(
        () => WorldMapClusterProjection.cluster<String>(const [], radius: 0),
        throwsArgumentError,
      );
      expect(
        () => WorldMapClusterProjection.cluster<String>(
          const [
            WorldMapClusterPoint(
              key: ' ',
              kind: WorldMapOverlayKind.custom,
              value: 'invalid',
              x: 1,
              y: 1,
            ),
          ],
          radius: 20,
        ),
        throwsArgumentError,
      );
    });
  });
}
