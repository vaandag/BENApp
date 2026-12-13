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

    test('rejects an invalid cluster radius', () {
      expect(
        () => MapClusterProjection.cluster<int>(const [], radius: 0),
        throwsArgumentError,
      );
    });
  });
}
