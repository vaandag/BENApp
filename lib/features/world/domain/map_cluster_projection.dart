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


/// Geographic coordinate used when zooming into a screen-space memory cluster.
final class MapClusterCoordinate {
  const MapClusterCoordinate({
    required this.latitude,
    required this.longitude,
  });

  final double latitude;
  final double longitude;
}

/// Minimal wrapped-longitude bounds for a cluster camera target.
///
/// Longitudes are unwrapped relative to the first valid point before bounds
/// are calculated, so nearby points on opposite sides of +/-180° stay nearby.
final class MapClusterCameraTarget {
  const MapClusterCameraTarget({
    required this.latitude,
    required this.longitude,
    required this.latitudeSpan,
    required this.longitudeSpan,
  });

  final double latitude;
  final double longitude;
  final double latitudeSpan;
  final double longitudeSpan;

  bool get isEffectivelySameLocation =>
      latitudeSpan < 0.00002 && longitudeSpan < 0.00002;

  static MapClusterCameraTarget? fromCoordinates(
    Iterable<MapClusterCoordinate> input,
  ) {
    final coordinates = input.where((point) =>
        point.latitude.isFinite &&
        point.longitude.isFinite &&
        point.latitude >= -90 &&
        point.latitude <= 90 &&
        point.longitude >= -180 &&
        point.longitude <= 180).toList(growable: false);
    if (coordinates.isEmpty) return null;

    var minLatitude = coordinates.first.latitude;
    var maxLatitude = coordinates.first.latitude;
    final referenceLongitude = coordinates.first.longitude;
    var minLongitude = 0.0;
    var maxLongitude = 0.0;

    for (var index = 0; index < coordinates.length; index++) {
      final point = coordinates[index];
      minLatitude = math.min(minLatitude, point.latitude).toDouble();
      maxLatitude = math.max(maxLatitude, point.latitude).toDouble();

      var unwrapped = point.longitude - referenceLongitude;
      while (unwrapped > 180) {
        unwrapped -= 360;
      }
      while (unwrapped < -180) {
        unwrapped += 360;
      }
      if (index == 0) {
        minLongitude = unwrapped;
        maxLongitude = unwrapped;
      } else {
        minLongitude = math.min(minLongitude, unwrapped).toDouble();
        maxLongitude = math.max(maxLongitude, unwrapped).toDouble();
      }
    }

    final centerLongitude = referenceLongitude +
        (minLongitude + maxLongitude) / 2;
    final normalizedLongitude =
        ((centerLongitude + 180) % 360 + 360) % 360 - 180;

    return MapClusterCameraTarget(
      latitude: (minLatitude + maxLatitude) / 2,
      longitude: normalizedLongitude,
      latitudeSpan: maxLatitude - minLatitude,
      longitudeSpan: maxLongitude - minLongitude,
    );
  }
}
