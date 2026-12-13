import '../../../models/memory.dart';

/// Immutable year/month projection for the permanent-memory tree.
final class MemoryTreeMonthBranch {
  const MemoryTreeMonthBranch({
    required this.month,
    required this.memories,
  });

  final int month;
  final List<Memory> memories;

  int get memoryCount => memories.length;
}

final class MemoryTreeYearBranch {
  const MemoryTreeYearBranch({
    required this.year,
    required this.months,
  });

  final int year;
  final List<MemoryTreeMonthBranch> months;

  int get memoryCount =>
      months.fold(0, (total, month) => total + month.memoryCount);
}

/// Stories stay in their separate archive and never become tree branches.
final class MemoryTreeProjection {
  const MemoryTreeProjection({
    required this.memories,
    required this.years,
    required this.locatedCount,
  });

  final List<Memory> memories;
  final List<MemoryTreeYearBranch> years;
  final int locatedCount;

  int get yearCount => years.length;

  factory MemoryTreeProjection.fromMemories(Iterable<Memory> source) {
    final unique = <String, Memory>{};
    for (final memory in source) {
      if (memory.isStory || memory.isExpired) continue;
      unique.putIfAbsent(memory.id, () => memory);
    }

    final memories = unique.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final grouped = <int, Map<int, List<Memory>>>{};

    for (final memory in memories) {
      grouped
          .putIfAbsent(memory.createdAt.year, () => <int, List<Memory>>{})
          .putIfAbsent(memory.createdAt.month, () => <Memory>[])
          .add(memory);
    }

    final years = grouped.entries.map((yearEntry) {
      final months = yearEntry.value.entries.map((monthEntry) {
        final monthMemories = List<Memory>.unmodifiable(monthEntry.value
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
        return MemoryTreeMonthBranch(
          month: monthEntry.key,
          memories: monthMemories,
        );
      }).toList()
        ..sort((a, b) => b.month.compareTo(a.month));

      return MemoryTreeYearBranch(
        year: yearEntry.key,
        months: List<MemoryTreeMonthBranch>.unmodifiable(months),
      );
    }).toList()
      ..sort((a, b) => b.year.compareTo(a.year));

    final locatedCount = memories.where((memory) {
      final latitude = memory.latitude;
      final longitude = memory.longitude;
      return latitude != null &&
          longitude != null &&
          latitude.isFinite &&
          longitude.isFinite &&
          latitude >= -90 &&
          latitude <= 90 &&
          longitude >= -180 &&
          longitude <= 180;
    }).length;

    return MemoryTreeProjection(
      memories: List<Memory>.unmodifiable(memories),
      years: List<MemoryTreeYearBranch>.unmodifiable(years),
      locatedCount: locatedCount,
    );
  }
}
