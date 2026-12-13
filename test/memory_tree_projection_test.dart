import 'package:flutter_test/flutter_test.dart';
import 'package:benapp/features/memories/domain/memory_tree_projection.dart';
import 'package:benapp/models/memory.dart';

Memory _memory(
  String id,
  DateTime createdAt, {
  String postType = 'memory',
  double? latitude,
  double? longitude,
}) {
  return Memory(
    id: id,
    type: MemoryType.text,
    text: 'Anı ' + id,
    postType: postType,
    latitude: latitude,
    longitude: longitude,
    createdAt: createdAt,
  );
}

void main() {
  group('MemoryTreeProjection', () {
    test('keeps permanent memories and groups newest year/month first', () {
      final tree = MemoryTreeProjection.fromMemories([
        _memory('older', DateTime(2022, 12, 2)),
        _memory('newer-month', DateTime(2024, 8, 3)),
        _memory('newest-year', DateTime(2025, 1, 5)),
        _memory('older-month', DateTime(2024, 2, 7)),
        _memory('story', DateTime(2025, 2, 1), postType: 'story'),
      ]);

      expect(tree.memories.map((memory) => memory.id),
          ['newest-year', 'newer-month', 'older-month', 'older']);
      expect(tree.years.map((year) => year.year), [2025, 2024, 2022]);
      expect(tree.years[1].months.map((month) => month.month), [8, 2]);
      expect(tree.years[1].memoryCount, 2);
      expect(tree.yearCount, 3);
    });

    test('counts only valid coordinates as personal map traces', () {
      final tree = MemoryTreeProjection.fromMemories([
        _memory('located', DateTime(2024, 1), latitude: 41.0, longitude: 29.0),
        _memory('missing-lng', DateTime(2024, 2), latitude: 41.0),
        _memory('out-of-range', DateTime(2024, 3), latitude: 91.0, longitude: 29.0),
        _memory('not-finite', DateTime(2024, 4), latitude: double.nan, longitude: 29.0),
      ]);

      expect(tree.memories.length, 4);
      expect(tree.locatedCount, 1);
    });

    test('does not duplicate memory ids and handles an empty tree', () {
      final repeated = _memory('same', DateTime(2024, 1));
      final tree = MemoryTreeProjection.fromMemories([repeated, repeated]);
      final empty = MemoryTreeProjection.fromMemories(const <Memory>[]);

      expect(tree.memories.length, 1);
      expect(tree.years.single.memoryCount, 1);
      expect(empty.memories, isEmpty);
      expect(empty.years, isEmpty);
      expect(empty.locatedCount, 0);
    });
  });
}
