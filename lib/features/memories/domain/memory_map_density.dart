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
