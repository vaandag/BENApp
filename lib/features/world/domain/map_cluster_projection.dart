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

/// A compact, testable summary of Story and permanent-memory content in a
/// visible map cluster. It describes the existing memories; it never changes
/// ownership, visibility or the canonical Memory records.
final class MapClusterComposition {
  const MapClusterComposition({
    required this.storyCount,
    required this.permanentMemoryCount,
  });

  final int storyCount;
  final int permanentMemoryCount;

  int get totalCount => storyCount + permanentMemoryCount;
  bool get isMixed => storyCount > 0 && permanentMemoryCount > 0;

  double get storyShare =>
      totalCount == 0 ? 0 : storyCount / totalCount;

  double get permanentMemoryShare =>
      totalCount == 0 ? 0 : permanentMemoryCount / totalCount;

  String get accessibilityLabel {
    if (isMixed) {
      return '$totalCount anı: $storyCount Story ve $permanentMemoryCount Kalıcı Anı';
    }
    if (storyCount > 0) return '$totalCount Story';
    if (permanentMemoryCount > 0) return '$totalCount Kalıcı Anı';
    return 'Boş harita kümesi';
  }

  static MapClusterComposition fromStoryFlags(Iterable<bool> storyFlags) {
    var stories = 0;
    var permanent = 0;
    for (final isStory in storyFlags) {
      if (isStory) {
        stories++;
      } else {
        permanent++;
      }
    }
    return MapClusterComposition(
      storyCount: stories,
      permanentMemoryCount: permanent,
    );
  }
}

/// Keeps taps on map-memory clusters spatial-first on the public map.
///
/// A cluster with distinct coordinates zooms into the area so finer map
/// detail can be discovered progressively. Co-located clusters and personal
/// profile previews open their memory gallery instead.
abstract final class MapMemoryClusterInteractionPolicy {
  const MapMemoryClusterInteractionPolicy._();

  static bool shouldZoomOnTap({
    required bool isCluster,
    required bool isProfilePreview,
    required bool hasDistinctLocations,
  }) =>
      isCluster && !isProfilePreview && hasDistinctLocations;
}

import 'world_map_zoom_level_policy.dart';

/// Zoom-aware spatial grouping for dense BEN memory markers.
final class MapClusterProjection {
  const MapClusterProjection._();

  static const double individualPinZoomThreshold =
      WorldMapZoomLevelPolicy.individualMemoryPinsStartZoom;
  static bool shouldShowIndividualPins(double zoom) =>
      WorldMapZoomLevelPolicy.shouldShowIndividualMemoryPins(zoom);

  static double radiusForZoom(double zoom) {
    if (!zoom.isFinite) return 82;

    double interpolate(double start, double end, double progress) {
      final normalizedProgress = progress.clamp(0.0, 1.0).toDouble();
      return start + (end - start) * normalizedProgress;
    }

    if (zoom <= 12) return 104;
    if (zoom < 14) return interpolate(104, 78, (zoom - 12) / 2);
    if (zoom < 16) return interpolate(78, 62, (zoom - 14) / 2);
    if (zoom < 18) return interpolate(62, 46, (zoom - 16) / 2);
    return 46;
  }



  /// Merges screen-space markers whose rendered cards would overlap.
  ///
  /// A single memory uses the larger preview-card footprint; any group uses
  /// the compact cluster-tile footprint. Repeating after each merge accounts
  /// for the fact that a merged group's new center may collide with another
  /// marker even when its original members did not.
  static List<MapProjectedCluster<T>> declutter<T>(
    Iterable<MapProjectedCluster<T>> input, {
    required double singleHalfWidth,
    required double singleHalfHeight,
    required double clusterHalfWidth,
    required double clusterHalfHeight,
    double spacing = 8,
  }) {
    final dimensions = [
      singleHalfWidth,
      singleHalfHeight,
      clusterHalfWidth,
      clusterHalfHeight,
      spacing,
    ];
    if (dimensions.any((value) => !value.isFinite) ||
        singleHalfWidth <= 0 ||
        singleHalfHeight <= 0 ||
        clusterHalfWidth <= 0 ||
        clusterHalfHeight <= 0 ||
        spacing < 0) {
      throw ArgumentError('Kart ölçüleri ve boşluk değerleri geçerli olmalı.');
    }

    var clusters = input.toList(growable: false);
    if (clusters.length < 2) return clusters;

    while (true) {
      final parents = List<int>.generate(clusters.length, (index) => index);
      final ranks = List<int>.filled(clusters.length, 0);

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

      double halfWidth(MapProjectedCluster<T> cluster) =>
          cluster.isCluster ? clusterHalfWidth : singleHalfWidth;
      double halfHeight(MapProjectedCluster<T> cluster) =>
          cluster.isCluster ? clusterHalfHeight : singleHalfHeight;

      // Marker footprints are bounded by the largest single/cluster card.
      // A spatial cell this wide guarantees that every possible collision is
      // found in the current or one of the eight neighbouring cells.
      final maxHalfWidth =
          math.max(singleHalfWidth, clusterHalfWidth).toDouble();
      final maxHalfHeight =
          math.max(singleHalfHeight, clusterHalfHeight).toDouble();
      final cellWidth = maxHalfWidth * 2 + spacing;
      final cellHeight = maxHalfHeight * 2 + spacing;
      final buckets = <(int, int), List<int>>{};

      for (var first = 0; first < clusters.length; first++) {
        final a = clusters[first];
        if (!a.centerX.isFinite || !a.centerY.isFinite) continue;

        final cellX = (a.centerX / cellWidth).floor();
        final cellY = (a.centerY / cellHeight).floor();

        for (var dx = -1; dx <= 1; dx++) {
          for (var dy = -1; dy <= 1; dy++) {
            final neighbours = buckets[(cellX + dx, cellY + dy)];
            if (neighbours == null) continue;

            for (final second in neighbours) {
              // An edge inside an existing connected component cannot change
              // the result. Avoid repeating footprint math for that pair.
              if (find(first) == find(second)) continue;

              final b = clusters[second];
              final overlapX = (a.centerX - b.centerX).abs() <
                  halfWidth(a) + halfWidth(b) + spacing;
              final overlapY = (a.centerY - b.centerY).abs() <
                  halfHeight(a) + halfHeight(b) + spacing;
              if (overlapX && overlapY) union(first, second);
            }
          }
        }

        (buckets[(cellX, cellY)] ??= <int>[]).add(first);
      }

      final groups = <int, List<MapProjectedCluster<T>>>{};
      for (var index = 0; index < clusters.length; index++) {
        (groups[find(index)] ??= <MapProjectedCluster<T>>[]).add(clusters[index]);
      }
      if (groups.length == clusters.length) {
        return List<MapProjectedCluster<T>>.unmodifiable(clusters);
      }

      clusters = groups.values.map((group) {
        final values = <T>[];
        var weightedX = 0.0;
        var weightedY = 0.0;
        var weightTotal = 0;
        for (final cluster in group) {
          values.addAll(cluster.values);
          final weight = cluster.values.length;
          weightedX += cluster.centerX * weight;
          weightedY += cluster.centerY * weight;
          weightTotal += weight;
        }
        return MapProjectedCluster<T>(
          values: List<T>.unmodifiable(values),
          centerX: weightedX / weightTotal,
          centerY: weightedY / weightTotal,
        );
      }).toList(growable: false);
    }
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
            if (find(index) == find(neighborIndex)) continue;
            final other = points[neighborIndex];
            final deltaX = point.x - other.x;
            final deltaY = point.y - other.y;
            // Compare squared distances: this hot path runs for every nearby
            // pair while the user pans or zooms a dense map viewport.
            if (deltaX * deltaX + deltaY * deltaY <= radius * radius) {
              union(index, neighborIndex);
            }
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


/// Determines when already-authorized local cluster items must be shown
/// instead of leaving the user with an empty gallery after a server response.
final class MapClusterGalleryPolicy {
  const MapClusterGalleryPolicy._();

  static bool shouldUseLocalFallback({
    required int serverItemCount,
    required int localItemCount,
  }) =>
      serverItemCount == 0 && localItemCount > 0;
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
/// Geographic search rectangle around a map cluster. west > east means
/// the rectangle crosses the antimeridian, matching MemoryMapBounds semantics.
final class MapClusterBounds {
  const MapClusterBounds({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  final double south;
  final double west;
  final double north;
  final double east;

  bool get crossesAntimeridian => west > east;
}

/// Geographic extent and camera target for a screen-space cluster.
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

  /// Expands small clusters by roughly 25 metres and larger clusters by 12%.
  /// This gives the server a bounded, paginatable area for the selected group.
  /// Longitude padding is adjusted for latitude and wrapped at +/-180 degrees.
  MapClusterBounds get paddedBounds {
    const minimumLatitudePadding = 0.00025;
    final latitudePadding = math.max(
      latitudeSpan * .12,
      minimumLatitudePadding,
    ).toDouble();
    final longitudeScale = math.cos(latitude * math.pi / 180)
        .abs()
        .clamp(.01, 1.0)
        .toDouble();
    final longitudePadding = math.max(
      longitudeSpan * .12,
      minimumLatitudePadding / longitudeScale,
    ).toDouble();

    double normalizeLongitude(double value) =>
        ((value + 180) % 360 + 360) % 360 - 180;

    return MapClusterBounds(
      south: (latitude - latitudeSpan / 2 - latitudePadding)
          .clamp(-90.0, 90.0)
          .toDouble(),
      west: normalizeLongitude(
        longitude - longitudeSpan / 2 - longitudePadding,
      ),
      north: (latitude + latitudeSpan / 2 + latitudePadding)
          .clamp(-90.0, 90.0)
          .toDouble(),
      east: normalizeLongitude(
        longitude + longitudeSpan / 2 + longitudePadding,
      ),
    );
  }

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
