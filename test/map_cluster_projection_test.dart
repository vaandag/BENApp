import 'package:benapp/features/world/domain/map_cluster_projection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MapClusterProjection', () {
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

    test('tightens cluster radius as the camera zooms in', () {
      expect(
        MapClusterProjection.radiusForZoom(12),
        greaterThan(MapClusterProjection.radiusForZoom(15)),
      );
      expect(
        MapClusterProjection.radiusForZoom(15),
        greaterThan(MapClusterProjection.radiusForZoom(18)),
      );
    });

    test('rejects an invalid cluster radius', () {
      expect(
        () => MapClusterProjection.cluster<int>(const [], radius: 0),
        throwsArgumentError,
      );
    });
  });
}
