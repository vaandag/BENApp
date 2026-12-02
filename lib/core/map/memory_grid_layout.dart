import 'dart:math' as math;

import '../../models/memory.dart';

/// A memory marker or a cluster positioned at the real geographic centroid.
class MemoryGridCoordinate {
  final double latitude;
  final double longitude;

  const MemoryGridCoordinate(this.latitude, this.longitude);
}

class MemoryGridPlacement {
  final Memory? memory;
  final List<Memory> clusteredMemories;
  final MemoryGridCoordinate position;
  final String cellKey;
  final int cellCount;

  const MemoryGridPlacement.pin({
    required Memory this.memory,
    required this.position,
    required this.cellKey,
    required this.cellCount,
  }) : clusteredMemories = const <Memory>[];

  const MemoryGridPlacement.cluster({
    required this.clusteredMemories,
    required this.position,
    required this.cellKey,
  })  : memory = null,
        cellCount = clusteredMemories.length;

  bool get isCluster => memory == null;
}

/// Zoom-aware clustering which never invents a display location for a pin.
///
/// Individual memories always use their saved latitude/longitude. Nearby
/// memories are represented by one cluster at the geographic centroid of its
/// members. As the camera zooms in, clusters split and the individual markers
/// reappear at their original saved coordinates.
abstract final class MemoryGridLayout {
  static const double _earthRadiusMeters = 6378137.0;
  static const double _worldCircumferenceMeters =
      2 * math.pi * _earthRadiusMeters;
  static const double _tileSizePixels = 256.0;
  static const double _clusterRadiusPixels = 52.0;
  static const double _maxMercatorLatitude = 85.05112878;

  static List<MemoryGridPlacement> arrange(
    Iterable<Memory> memories, {
    required double zoom,
  }) {
    final safeZoom = zoom.isFinite ? zoom.clamp(2.0, 22.0).toDouble() : 15.0;
    final metersPerPixel = _worldCircumferenceMeters /
        (_tileSizePixels * math.pow(2.0, safeZoom));
    final radiusMeters = metersPerPixel * _clusterRadiusPixels;
    final radiusSquared = radiusMeters * radiusMeters;

    final projected = memories
        .where((memory) =>
            memory.hasLocation &&
            !memory.isExpired &&
            _isValidLocation(memory.latitude!, memory.longitude!))
        .map((memory) => _project(
              memory,
              memory.latitude!,
              memory.longitude!,
            ))
        .toList()
      ..sort((a, b) => a.memory.id.compareTo(b.memory.id));

    if (projected.isEmpty) return const <MemoryGridPlacement>[];

    // A small spatial hash keeps clustering efficient even with many pins.
    final buckets = <String, List<int>>{};
    final bucketSize = radiusMeters;
    String bucketKey(int x, int y) => '$x:$y';

    for (var index = 0; index < projected.length; index++) {
      final item = projected[index];
      final bucketX = (item.x / bucketSize).floor();
      final bucketY = (item.y / bucketSize).floor();
      buckets.putIfAbsent(bucketKey(bucketX, bucketY), () => <int>[]).add(index);
    }

    final assigned = List<bool>.filled(projected.length, false);
    final placements = <MemoryGridPlacement>[];

    for (var index = 0; index < projected.length; index++) {
      if (assigned[index]) continue;

      final anchor = projected[index];
      final bucketX = (anchor.x / bucketSize).floor();
      final bucketY = (anchor.y / bucketSize).floor();
      final candidates = <int>[];

      for (var dx = -1; dx <= 1; dx++) {
        for (var dy = -1; dy <= 1; dy++) {
          candidates.addAll(
            buckets[bucketKey(bucketX + dx, bucketY + dy)] ?? const <int>[],
          );
        }
      }
      candidates.sort();

      final group = <_ProjectedMemory>[anchor];
      assigned[index] = true;

      // Compare each candidate with the fixed anchor, not with the expanding
      // group, so a long chain of nearby pins cannot become one huge cluster.
      for (final candidateIndex in candidates) {
        if (candidateIndex <= index || assigned[candidateIndex]) continue;
        final candidate = projected[candidateIndex];
        final deltaX = candidate.x - anchor.x;
        final deltaY = candidate.y - anchor.y;
        if ((deltaX * deltaX) + (deltaY * deltaY) <= radiusSquared) {
          group.add(candidate);
          assigned[candidateIndex] = true;
        }
      }

      if (group.length == 1) {
        final memory = anchor.memory;
        placements.add(MemoryGridPlacement.pin(
          memory: memory,
          position: MemoryGridCoordinate(
            memory.latitude!,
            memory.longitude!,
          ),
          cellKey: 'pin:${memory.id}',
          cellCount: 1,
        ));
        continue;
      }

      final centerX =
          group.fold<double>(0, (sum, item) => sum + item.x) / group.length;
      final centerY =
          group.fold<double>(0, (sum, item) => sum + item.y) / group.length;
      final members = group.map((item) => item.memory).toList(growable: false);
      placements.add(MemoryGridPlacement.cluster(
        clusteredMemories: List<Memory>.unmodifiable(members),
        position: _unproject(centerX, centerY),
        cellKey: 'cluster:${members.map((memory) => memory.id).join('|')}',
      ));
    }

    return List<MemoryGridPlacement>.unmodifiable(placements);
  }

  static bool _isValidLocation(double latitude, double longitude) =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -_maxMercatorLatitude &&
      latitude <= _maxMercatorLatitude &&
      longitude >= -180 &&
      longitude <= 180;

  static _ProjectedMemory _project(
    Memory memory,
    double latitude,
    double longitude,
  ) {
    final boundedLatitude =
        latitude.clamp(-_maxMercatorLatitude, _maxMercatorLatitude);
    final boundedRadians = boundedLatitude * math.pi / 180.0;
    final x = _earthRadiusMeters * longitude * math.pi / 180.0;
    final y = _earthRadiusMeters *
        math.log(math.tan(math.pi / 4.0 + boundedRadians / 2.0));
    return _ProjectedMemory(memory: memory, x: x, y: y);
  }

  static MemoryGridCoordinate _unproject(double x, double y) {
    final longitude = x / _earthRadiusMeters * 180.0 / math.pi;
    final wrappedLongitude = ((longitude + 540.0) % 360.0) - 180.0;
    final latitude =
        (2.0 * math.atan(math.exp(y / _earthRadiusMeters)) - math.pi / 2.0) *
            180.0 /
            math.pi;
    return MemoryGridCoordinate(
      latitude.clamp(-_maxMercatorLatitude, _maxMercatorLatitude).toDouble(),
      wrappedLongitude,
    );
  }
}

class _ProjectedMemory {
  final Memory memory;
  final double x;
  final double y;

  const _ProjectedMemory({
    required this.memory,
    required this.x,
    required this.y,
  });
}
