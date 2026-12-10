import '../../../models/memory.dart';

/// Geographic rectangle currently visible in the BEN World map viewport.
final class MemoryMapBounds {
  MemoryMapBounds({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  }) {
    if (!south.isFinite ||
        !west.isFinite ||
        !north.isFinite ||
        !east.isFinite ||
        south < -90 ||
        north > 90 ||
        south > north ||
        west < -180 ||
        west > 180 ||
        east < -180 ||
        east > 180) {
      throw ArgumentError('Harita alanı geçerli koordinatlar içermeli.');
    }
  }

  final double south;
  final double west;
  final double north;
  final double east;

  /// west > east represents a viewport crossing the antimeridian.
  bool get crossesAntimeridian => west > east;

  Map<String, String> toQueryParameters() => {
        'south': south.toStringAsFixed(6),
        'west': west.toStringAsFixed(6),
        'north': north.toStringAsFixed(6),
        'east': east.toStringAsFixed(6),
      };

  String get signature =>
      '${south.toStringAsFixed(4)}:${west.toStringAsFixed(4)}:'
      '${north.toStringAsFixed(4)}:${east.toStringAsFixed(4)}';
}

/// A server-authorized map page. totalCount is the full viewport count, not
/// merely the number of rows returned in this page.
final class MemoryMapPage {
  MemoryMapPage({
    required Iterable<Memory> items,
    required this.totalCount,
    required this.nextCursor,
    required this.hasMore,
  }) : items = List<Memory>.unmodifiable(items) {
    if (totalCount < 0 || nextCursor < 0) {
      throw ArgumentError('Harita anı sayfalaması geçersiz.');
    }
  }

  final List<Memory> items;
  final int totalCount;
  final int nextCursor;
  final bool hasMore;
}
