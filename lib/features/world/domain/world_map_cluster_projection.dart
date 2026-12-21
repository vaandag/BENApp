import 'dart:math' as math;

import 'map_overlay_layout.dart';

/// A canonical map item after its geographic coordinate has been projected
/// into screen space by the active map controller.
final class WorldMapClusterPoint<T> {
  const WorldMapClusterPoint({
    required this.key,
    required this.kind,
    required this.value,
    required this.x,
    required this.y,
    this.itemCount = 1,
  });

  final String key;
  final WorldMapOverlayKind kind;
  final T value;
  final double x;
  final double y;
  final int itemCount;
}

/// A connected screen-space group. Values and their canonical coordinates are
/// never changed; only the visual grouping and display centre are derived.
final class WorldMapCluster<T> {
  const WorldMapCluster({
    required this.points,
    required this.centerX,
    required this.centerY,
    required this.composition,
  });

  final List<WorldMapClusterPoint<T>> points;
  final double centerX;
  final double centerY;
  final WorldMapClusterComposition composition;

  bool get isCluster => points.length > 1;
  int get count => points.length;
}

/// Sponsored and density layers never collapse into actionable count badges.
/// Sponsored placements remain independent and only use collision offsets.
abstract final class WorldMapClusterLayerPolicy {
  static bool canCluster(WorldMapOverlayKind kind)=>kind!=WorldMapOverlayKind.sponsored&&kind!=WorldMapOverlayKind.density;
}

/// Counts the different BEN World content layers inside one visual cluster.
final class WorldMapClusterComposition {
  WorldMapClusterComposition._(Map<WorldMapOverlayKind, int> counts)
      : counts = Map<WorldMapOverlayKind, int>.unmodifiable(counts);

  final Map<WorldMapOverlayKind, int> counts;

  int get totalCount => counts.values.fold<int>(0, (sum, count) => sum + count);

  int countFor(WorldMapOverlayKind kind) => counts[kind] ?? 0;

  bool get isMixed => counts.values.where((count) => count > 0).length > 1;

  String get accessibilityLabel {
    const labels = <WorldMapOverlayKind, String>{
      WorldMapOverlayKind.memory: 'anı',
      WorldMapOverlayKind.sponsored: 'reklam',
      WorldMapOverlayKind.communityEvent: 'etkinlik',
      WorldMapOverlayKind.density: 'yoğunluk alanı',
      WorldMapOverlayKind.place: 'mekân',
      WorldMapOverlayKind.custom: 'özel içerik',
    };
    final parts = <String>[];
    for (final kind in WorldMapOverlayKind.values) {
      final count = countFor(kind);
      if (count > 0) parts.add('$count ${labels[kind]}');
    }
    return parts.isEmpty ? 'Boş harita kümesi' : parts.join(', ');
  }

  static WorldMapClusterComposition fromPoints<T>(
    Iterable<WorldMapClusterPoint<T>> points,
  ) {
    final counts = <WorldMapOverlayKind, int>{};
    for (final point in points) {
      counts.update(
        point.kind,
        (count) => count + point.itemCount,
        ifAbsent: () => point.itemCount,
      );
    }
    return WorldMapClusterComposition._(counts);
  }
}


/// Decides whether a mixed-content cluster can be explored spatially before
/// its item list is shown. Co-located content remains a tap-to-list group.
abstract final class WorldMapClusterNavigationPolicy {
  static const minimumScreenSpread = 26.0;
  static const maximumZoom = 20.0;

  static bool shouldZoomIn({
    required double currentZoom,
    required double screenSpread,
  }) =>
      currentZoom.isFinite &&
      screenSpread.isFinite &&
      currentZoom < maximumZoom - .05 &&
      screenSpread >= minimumScreenSpread;

  /// Returns the diagonal extent of projected points in screen pixels.
  /// Invalid projections are ignored and fewer than two points have no spread.
  static double screenSpread(Iterable<(double, double)> input) {
    final points = input
        .where((point) => point.$1.isFinite && point.$2.isFinite)
        .toList(growable: false);
    if (points.length < 2) return 0;

    var minX = points.first.$1;
    var maxX = points.first.$1;
    var minY = points.first.$2;
    var maxY = points.first.$2;
    for (final point in points.skip(1)) {
      minX = math.min(minX, point.$1).toDouble();
      maxX = math.max(maxX, point.$1).toDouble();
      minY = math.min(minY, point.$2).toDouble();
      maxY = math.max(maxY, point.$2).toDouble();
    }
    final width = maxX - minX;
    final height = maxY - minY;
    return math.sqrt(width * width + height * height);
  }

  static double targetZoom({
    required double currentZoom,
    required double screenSpread,
  }) {
    if (!currentZoom.isFinite ||
        !screenSpread.isFinite ||
        currentZoom < 0 ||
        screenSpread < 0) {
      throw ArgumentError('Yakınlaştırma seviyesi ve küme yayılımı geçerli olmalı.');
    }
    final baseZoom = currentZoom.clamp(0.0, maximumZoom).toDouble();
    final extraZoom = ((screenSpread - minimumScreenSpread) / 120)
        .clamp(0.0, .6)
        .toDouble();
    return (baseZoom + 2.35 + extraZoom)
        .clamp(baseZoom, maximumZoom)
        .toDouble();
  }
}

/// Shared, zoom-aware clustering for point-based BEN World layers.
///
/// Memory Story/permanent-memory composition can still be shown by its
/// specialised memory tile, while this projection can group any combination
/// of map layer kinds without losing or rewriting their source records.
final class WorldMapClusterProjection {
  const WorldMapClusterProjection._();

  static double radiusForZoom(double zoom) {
    if (!zoom.isFinite) return 82;

    double interpolate(double start, double end, double progress) {
      final normalized = progress.clamp(0.0, 1.0).toDouble();
      return start + (end - start) * normalized;
    }

    if (zoom <= 12) return 104;
    if (zoom < 14) return interpolate(104, 78, (zoom - 12) / 2);
    if (zoom < 16) return interpolate(78, 62, (zoom - 14) / 2);
    if (zoom < 18) return interpolate(62, 46, (zoom - 16) / 2);
    return 46;
  }

  /// Finds connected components using a screen-space spatial hash.
  ///
  /// All finite points are retained exactly once. Points within [radius] are
  /// transitively grouped, so results do not depend on marker iteration order.
  static List<WorldMapCluster<T>> cluster<T>(
    Iterable<WorldMapClusterPoint<T>> input, {
    required double radius,
  }) {
    if (!radius.isFinite || radius <= 0) {
      throw ArgumentError('Kümeleme yarıçapı pozitif olmalı.');
    }

    final points = input.toList(growable: false);
    for (final point in points) {
      if (point.key.trim().isEmpty || point.itemCount < 1) {
        throw ArgumentError('Harita kümesi için kararlı bir anahtar gerekli.');
      }
    }
    final valid = points
        .where((point) => point.x.isFinite && point.y.isFinite)
        .toList(growable: false);
    if (valid.isEmpty) return List<WorldMapCluster<T>>.empty(growable: false);

    final parents = List<int>.generate(valid.length, (index) => index);
    final ranks = List<int>.filled(valid.length, 0);
    final buckets = <(int, int), List<int>>{};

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

    final squaredRadius = radius * radius;
    for (var index = 0; index < valid.length; index++) {
      final point = valid[index];
      final cellX = (point.x / radius).floor();
      final cellY = (point.y / radius).floor();

      for (var dx = -1; dx <= 1; dx++) {
        for (var dy = -1; dy <= 1; dy++) {
          final neighbors = buckets[(cellX + dx, cellY + dy)];
          if (neighbors == null) continue;
          for (final neighborIndex in neighbors) {
            if (find(index) == find(neighborIndex)) continue;
            final other = valid[neighborIndex];
            final deltaX = point.x - other.x;
            final deltaY = point.y - other.y;
            if (deltaX * deltaX + deltaY * deltaY <= squaredRadius) {
              union(index, neighborIndex);
            }
          }
        }
      }

      (buckets[(cellX, cellY)] ??= <int>[]).add(index);
    }

    final groups = <int, List<WorldMapClusterPoint<T>>>{};
    for (var index = 0; index < valid.length; index++) {
      (groups[find(index)] ??= <WorldMapClusterPoint<T>>[]).add(valid[index]);
    }

    final clusters = groups.values.map((group) {
      group.sort((a, b) => a.key.compareTo(b.key));
      final centerX =
          group.fold<double>(0, (sum, point) => sum + point.x) / group.length;
      final centerY =
          group.fold<double>(0, (sum, point) => sum + point.y) / group.length;
      return WorldMapCluster<T>(
        points: List<WorldMapClusterPoint<T>>.unmodifiable(group),
        centerX: centerX,
        centerY: centerY,
        composition: WorldMapClusterComposition.fromPoints(group),
      );
    }).toList(growable: false)
      ..sort((a, b) {
        final vertical = a.centerY.compareTo(b.centerY);
        if (vertical != 0) return vertical;
        final horizontal = a.centerX.compareTo(b.centerX);
        if (horizontal != 0) return horizontal;
        return a.points.first.key.compareTo(b.points.first.key);
      });

    return List<WorldMapCluster<T>>.unmodifiable(clusters);
  }
}
