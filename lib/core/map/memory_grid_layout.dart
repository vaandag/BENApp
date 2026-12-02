import 'dart:math' as math;

import '../../models/memory.dart';

/// A pin after its visual position has been arranged inside an invisible cell.
///
/// The original latitude/longitude stored on [memory] is never modified.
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

/// Deterministic, zoom-aware layout for BEN World memory pins.
///
/// The world is partitioned into invisible Web-Mercator cells. Clustering
/// adapts to the camera zoom: city view groups every occupied cell, district
/// view keeps small groups together, and street view reveals individual
/// memories unless a cell is exceptionally dense. Display offsets never
/// mutate the original memory coordinates.
///
/// This class only calculates display coordinates. It never writes to or
/// mutates the original [Memory] location values.
abstract final class MemoryGridLayout {
  static const double _earthRadiusMeters = 6378137.0;
  static const double _worldCircumferenceMeters =
      2 * math.pi * _earthRadiusMeters;
  static const double _tileSizePixels = 256.0;
  static const double _cellSizePixels = 96.0;

  static const double _maxMercatorLatitude = 85.05112878;

  static List<MemoryGridPlacement> arrange(
    Iterable<Memory> memories, {
    required double zoom,
  }) {
    final safeZoom = zoom.isFinite ? zoom.clamp(2.0, 22.0).toDouble() : 15.0;
    final metersPerPixel = _worldCircumferenceMeters /
        (_tileSizePixels * math.pow(2.0, safeZoom));
    final cellSizeMeters = metersPerPixel * _cellSizePixels;
    final cells = <String, List<_ProjectedMemory>>{};

    for (final memory in memories) {
      if (!memory.hasLocation ||
          memory.isExpired ||
          !_isValidLocation(memory.latitude!, memory.longitude!)) {
        continue;
      }

      final projected = _project(
        memory,
        memory.latitude!,
        memory.longitude!,
      );
      final cellX = (projected.x / cellSizeMeters).floor();
      final cellY = (projected.y / cellSizeMeters).floor();
      final cellKey = '$cellX:$cellY';
      cells.putIfAbsent(cellKey, () => <_ProjectedMemory>[]).add(projected);
    }

    final placements = <MemoryGridPlacement>[];
    final cellKeys = cells.keys.toList()..sort();

    for (final cellKey in cellKeys) {
      final members = cells[cellKey]!
        ..sort((a, b) => a.memory.id.compareTo(b.memory.id));

      final centerX =
          members.fold<double>(0, (sum, item) => sum + item.x) / members.length;
      final centerY =
          members.fold<double>(0, (sum, item) => sum + item.y) / members.length;
      final center = _unproject(centerX, centerY);

      final clusterThreshold = safeZoom < 12.5
          ? 1
          : safeZoom < 15.5
              ? 3
              : 8;
      if (members.length > clusterThreshold) {
        placements.add(MemoryGridPlacement.cluster(
          clusteredMemories: List<Memory>.unmodifiable(
            members.map((item) => item.memory),
          ),
          position: center,
          cellKey: cellKey,
        ));
        continue;
      }

      if (members.length == 1) {
        placements.add(MemoryGridPlacement.pin(
          memory: members.first.memory,
          position: MemoryGridCoordinate(
            members.first.memory.latitude!,
            members.first.memory.longitude!,
          ),
          cellKey: cellKey,
          cellCount: 1,
        ));
        continue;
      }

      final columns = math.sqrt(members.length).ceil();
      final rows = (members.length / columns).ceil();
      final gridDimension = math.max(columns, rows);
      final gapPixels = _cellSizePixels / (gridDimension + 1);
      final gapMeters = gapPixels * metersPerPixel;

      for (var index = 0; index < members.length; index++) {
        final column = index % columns;
        final row = index ~/ columns;
        final offsetX = (column - (columns - 1) / 2) * gapMeters;
        final offsetY = (row - (rows - 1) / 2) * gapMeters;

        placements.add(MemoryGridPlacement.pin(
          memory: members[index].memory,
          position: _unproject(centerX + offsetX, centerY + offsetY),
          cellKey: cellKey,
          cellCount: members.length,
        ));
      }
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
    final latRadians = latitude * math.pi / 180.0;
    final x = _earthRadiusMeters * longitude * math.pi / 180.0;
    final boundedLatitude =
        latitude.clamp(-_maxMercatorLatitude, _maxMercatorLatitude);
    final boundedRadians = boundedLatitude * math.pi / 180.0;
    final y = _earthRadiusMeters *
        math.log(math.tan(math.pi / 4.0 + boundedRadians / 2.0));

    // Keep the value referenced so the projection remains explicit about
    // using geographic latitude rather than raw degree-space distances.
    assert(latRadians.isFinite);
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
