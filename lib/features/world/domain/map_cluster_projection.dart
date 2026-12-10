import 'dart:math' as math;

/// A point projected from a memory coordinate into map-screen pixels.
final class MapProjectedPoint<T> {
  const MapProjectedPoint({
    required this.value,
    required this.x,
    required this.y,
  });

  final T value;
  final double x;
  final double y;
}

/// A screen-space cluster. The cluster never changes its canonical memories.
final class MapProjectedCluster<T> {
  const MapProjectedCluster({
    required this.values,
    required this.centerX,
    required this.centerY,
  });

  final List<T> values;
  final double centerX;
  final double centerY;

  bool get isCluster => values.length > 1;
}

/// Zoom-aware spatial grouping for dense BEN memory markers.
final class MapClusterProjection {
  const MapClusterProjection._();

  static double radiusForZoom(double zoom) {
    if (!zoom.isFinite) return 82;
    if (zoom >= 18) return 46;
    if (zoom >= 16) return 62;
    if (zoom >= 14) return 78;
    return 104;
  }

  /// Uses a screen-space spatial hash and connected components rather than
  /// first-anchor grouping. Nearby points cannot be split by iteration order.
  static List<MapProjectedCluster<T>> cluster<T>(
    Iterable<MapProjectedPoint<T>> input, {
    required double radius,
  }) {
    if (!radius.isFinite || radius <= 0) {
      throw ArgumentError('Kümeleme yarıçapı pozitif olmalı.');
    }
    final points = input
        .where((point) => point.x.isFinite && point.y.isFinite)
        .toList(growable: false);
    if (points.isEmpty) return List<MapProjectedCluster<T>>.empty(growable: false);

    final parents = List<int>.generate(points.length, (index) => index);
    final ranks = List<int>.filled(points.length, 0);
    final buckets = <String, List<int>>{};

    int find(int value) {
      var root = value;
      while (parents[root] != root) {
        root = parents[root];
      }
      while (parents[value] != value) {
        final next = parents[value];
        parents[value] = root;
        value = next;
      }
      return root;
    }

    void union(int first, int second) {
      var rootA = find(first);
      var rootB = find(second);
      if (rootA == rootB) return;
      if (ranks[rootA] < ranks[rootB]) {
        final swap = rootA;
        rootA = rootB;
        rootB = swap;
      }
      parents[rootB] = rootA;
      if (ranks[rootA] == ranks[rootB]) ranks[rootA]++;
    }

    for (var index = 0; index < points.length; index++) {
      final point = points[index];
      final cellX = (point.x / radius).floor();
      final cellY = (point.y / radius).floor();

      for (var dx = -1; dx <= 1; dx++) {
        for (var dy = -1; dy <= 1; dy++) {
          final neighbors = buckets['${cellX + dx}:${cellY + dy}'];
          if (neighbors == null) continue;
          for (final neighborIndex in neighbors) {
            final other = points[neighborIndex];
            final distance = math.sqrt(
              math.pow(point.x - other.x, 2) +
                  math.pow(point.y - other.y, 2),
            );
            if (distance <= radius) union(index, neighborIndex);
          }
        }
      }

      (buckets['$cellX:$cellY'] ??= <int>[]).add(index);
    }

    final groups = <int, List<MapProjectedPoint<T>>>{};
    for (var index = 0; index < points.length; index++) {
      (groups[find(index)] ??= <MapProjectedPoint<T>>[]).add(points[index]);
    }

    return groups.values.map((group) {
      final centerX =
          group.fold<double>(0, (sum, point) => sum + point.x) / group.length;
      final centerY =
          group.fold<double>(0, (sum, point) => sum + point.y) / group.length;
      return MapProjectedCluster<T>(
        values: List<T>.unmodifiable(group.map((point) => point.value)),
        centerX: centerX,
        centerY: centerY,
      );
    }).toList(growable: false);
  }
}
