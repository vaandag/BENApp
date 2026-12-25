import 'dart:math' as math;

import '../../../models/memory.dart';

/// One aggregated BEN memory-density cell returned for a map viewport.
final class MemoryMapDensityCell {
  const MemoryMapDensityCell({
    required this.latitude,
    required this.longitude,
    required this.count,
  });

  final double latitude;
  final double longitude;
  final int count;

  factory MemoryMapDensityCell.fromJson(Map<String, dynamic> json) {
    final latitude = _number(json['lat']);
    final longitude = _number(json['lng']);
    final count = _integer(json['count']);
    if (latitude == null ||
        longitude == null ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180 ||
        count == null ||
        count < 1) {
      throw const FormatException('BEN yoğunluk hücresi geçersiz.');
    }
    return MemoryMapDensityCell(
      latitude: latitude,
      longitude: longitude,
      count: count,
    );
  }
}

/// Builds an immediate, client-side density fallback from memory records
/// that have already passed the server's visibility and privacy checks.
/// The authoritative density endpoint replaces this summary when it returns.
abstract final class MemoryMapDensityFallbackBuilder {
  static List<MemoryMapDensityCell> build(
    Iterable<Memory> memories, {
    required double cellSize,
    int limit = 240,
  }) {
    if (!cellSize.isFinite || cellSize < 0.001 || cellSize > 1.0 ||
        limit < 1 || limit > 300) {
      throw ArgumentError('Harita yoğunluk yedeği parametreleri geçersiz.');
    }

    final groups = <(int, int), List<Memory>>{};
    for (final memory in memories) {
      final latitude = memory.latitude;
      final longitude = memory.longitude;
      if (memory.entryFormat != 'post' ||
          memory.isExpired ||
          !memory.hasLocation ||
          latitude == null ||
          longitude == null ||
          !latitude.isFinite ||
          !longitude.isFinite ||
          latitude.abs() > 90 ||
          longitude.abs() > 180) {
        continue;
      }

      final latitudeCell = (latitude / cellSize).floor();
      final longitudeScale = math
          .cos(latitude * math.pi / 180)
          .abs()
          .clamp(0.05, 1.0)
          .toDouble();
      final longitudeCellSize = cellSize / longitudeScale;
      final longitudeCell = (longitude / longitudeCellSize).floor();
      (groups[(latitudeCell, longitudeCell)] ??= <Memory>[]).add(memory);
    }

    final cells = groups.values.map((items) {
      final latitude = items.fold<double>(
            0,
            (sum, memory) => sum + memory.latitude!,
          ) /
          items.length;
      final longitude = items.fold<double>(
            0,
            (sum, memory) => sum + memory.longitude!,
          ) /
          items.length;
      return MemoryMapDensityCell(
        latitude: latitude,
        longitude: longitude,
        count: items.length,
      );
    }).toList()
      ..sort((a, b) {
        final countOrder = b.count.compareTo(a.count);
        if (countOrder != 0) return countOrder;
        final latitudeOrder = a.latitude.compareTo(b.latitude);
        return latitudeOrder != 0
            ? latitudeOrder
            : a.longitude.compareTo(b.longitude);
      });

    return cells.take(limit).toList(growable: false);
  }
}

/// Keeps low-zoom memory-density glows visually subordinate to real pins.
abstract final class MemoryMapDensityVisualPolicy {
  static const double minimumDiameter = 40;
  static const double maximumDiameter = 68;

  /// Returns the exact on-screen footprint used by both collision layout and
  /// the painted density marker. Cell count and zoom influence size gently,
  /// without allowing a single dense cell to cover nearby memories.
  static double diameterFor({
    required int count,
    required double zoom,
  }) {
    if (count < 1) {
      throw ArgumentError('Yoğunluk hücresi en az bir anı içermeli.');
    }

    final safeZoom = zoom.isFinite
        ? zoom.clamp(0.0, 13.5).toDouble()
        : 0.0;
    final zoomProgress = safeZoom / 13.5;
    final zoomBase = 38.0 + zoomProgress * 12.0;
    final countBoost =
        (math.log(count + 1) * 4.2).clamp(0.0, 18.0).toDouble();

    return (zoomBase + countBoost)
        .clamp(minimumDiameter, maximumDiameter)
        .toDouble();
  }
}

/// Privacy-filtered density summary for one map viewport.
final class MemoryMapDensity {
  MemoryMapDensity({
    required Iterable<MemoryMapDensityCell> cells,
    required this.totalCount,
  }) : cells = List<MemoryMapDensityCell>.unmodifiable(cells) {
    if (totalCount < 0 ||
        this.cells.any((cell) => cell.count < 1) ||
        this.cells.fold<int>(0, (sum, cell) => sum + cell.count) > totalCount) {
      throw ArgumentError('BEN harita yoğunluk toplamı geçersiz.');
    }
  }

  final List<MemoryMapDensityCell> cells;
  final int totalCount;
}

double? _number(Object? value) =>
    value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');

int? _integer(Object? value) =>
    value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
