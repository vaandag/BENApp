import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/core/map/memory_grid_layout.dart';
import 'package:benapp/models/memory.dart';

Memory _memory(String id, double latitude, double longitude) => Memory(
      id: id,
      type: MemoryType.text,
      latitude: latitude,
      longitude: longitude,
      title: id,
      createdAt: DateTime.utc(2026, 1, 1),
    );

void main() {
  group('MemoryGridLayout', () {
    test('keeps a single pin at its original coordinates', () {
      final memory = _memory('one', 41.0082, 28.9784);

      final placements = MemoryGridLayout.arrange([memory], zoom: 16);

      expect(placements, hasLength(1));
      expect(placements.single.isCluster, isFalse);
      expect(placements.single.memory?.id, 'one');
      expect(placements.single.position.latitude, memory.latitude);
      expect(placements.single.position.longitude, memory.longitude);
    });

    test('separates colocated pins into deterministic grid slots', () {
      final memories = [
        _memory('a', 41.0082, 28.9784),
        _memory('b', 41.0082, 28.9784),
        _memory('c', 41.0082, 28.9784),
        _memory('d', 41.0082, 28.9784),
      ];

      final first = MemoryGridLayout.arrange(memories, zoom: 16);
      final second =
          MemoryGridLayout.arrange(memories.reversed, zoom: 16);

      expect(first, hasLength(4));
      expect(first.every((placement) => !placement.isCluster), isTrue);
      expect(
        first.map((placement) => '${placement.position.latitude.toStringAsFixed(8)},${placement.position.longitude.toStringAsFixed(8)}').toSet(),
        hasLength(4),
      );

      final firstById = {
        for (final placement in first) placement.memory!.id: placement.position,
      };
      final secondById = {
        for (final placement in second) placement.memory!.id: placement.position,
      };
      for (final id in firstById.keys) {
        expect(
          secondById[id]!.latitude,
          closeTo(firstById[id]!.latitude, 1e-9),
        );
        expect(
          secondById[id]!.longitude,
          closeTo(firstById[id]!.longitude, 1e-9),
        );
      }

      // Display positions are adjusted, but source memory coordinates stay put.
      expect(memories.every((memory) =>
          memory.latitude == 41.0082 && memory.longitude == 28.9784), isTrue);
    });

    test('keeps distant locations in separate invisible cells', () {
      final memories = [
        _memory('kadikoy', 40.9919, 29.0277),
        _memory('besiktas', 41.0432, 29.0057),
      ];

      final placements = MemoryGridLayout.arrange(memories, zoom: 16);

      expect(placements, hasLength(2));
      expect(placements.every((placement) => !placement.isCluster), isTrue);
      expect(placements.map((placement) => placement.cellKey).toSet(),
          hasLength(2));
      expect(placements.every((placement) => placement.cellCount == 1), isTrue);
    });

    test('groups very dense cells into a selectable cluster', () {
      final memories = List.generate(
        10,
        (index) => _memory('memory-$index', 41.0082, 28.9784),
      );

      final placements = MemoryGridLayout.arrange(memories, zoom: 17);

      expect(placements, hasLength(1));
      expect(placements.single.isCluster, isTrue);
      expect(placements.single.cellCount, 10);
      expect(placements.single.clusteredMemories, hasLength(10));
    });

    test('city zoom groups every occupied cell into a compact cluster', () {
      final memories = [
        _memory('a', 41.0082, 28.9784),
        _memory('b', 41.0082, 28.9784),
      ];

      final placements = MemoryGridLayout.arrange(memories, zoom: 11.5);

      expect(placements, hasLength(1));
      expect(placements.single.isCluster, isTrue);
      expect(placements.single.cellCount, 2);
    });

    test('district zoom groups four colocated memories but keeps pairs as pins', () {
      final pair = [
        _memory('a', 41.0082, 28.9784),
        _memory('b', 41.0082, 28.9784),
      ];
      final group = [
        ...pair,
        _memory('c', 41.0082, 28.9784),
        _memory('d', 41.0082, 28.9784),
      ];

      expect(
        MemoryGridLayout.arrange(pair, zoom: 14).every((item) => !item.isCluster),
        isTrue,
      );
      final placements = MemoryGridLayout.arrange(group, zoom: 14);
      expect(placements, hasLength(1));
      expect(placements.single.isCluster, isTrue);
      expect(placements.single.cellCount, 4);
    });

    test('street zoom reveals up to eight individual memories', () {
      final memories = List.generate(
        8,
        (index) => _memory('memory-$index', 41.0082, 28.9784),
      );

      final placements = MemoryGridLayout.arrange(memories, zoom: 17);

      expect(placements, hasLength(8));
      expect(placements.every((placement) => !placement.isCluster), isTrue);
    });

    test('street zoom still groups exceptionally dense cells', () {
      final memories = List.generate(
        9,
        (index) => _memory('memory-$index', 41.0082, 28.9784),
      );

      final placements = MemoryGridLayout.arrange(memories, zoom: 17);

      expect(placements, hasLength(1));
      expect(placements.single.isCluster, isTrue);
      expect(placements.single.cellCount, 9);
    });
  });
}
