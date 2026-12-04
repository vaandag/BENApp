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
    test('a lone pin always stays at its saved coordinates', () {
      final memory = _memory('one', 41.0082, 28.9784);

      for (final zoom in [10.0, 14.0, 17.5, 20.0]) {
        final placements = MemoryGridLayout.arrange([memory], zoom: zoom);
        expect(placements, hasLength(1));
        expect(placements.single.isCluster, isFalse);
        expect(placements.single.memory?.id, 'one');
        expect(placements.single.position.latitude, memory.latitude);
        expect(placements.single.position.longitude, memory.longitude);
      }
    });

    test('co-located pins cluster without being moved into artificial slots', () {
      final memories = [
        _memory('a', 41.0082, 28.9784),
        _memory('b', 41.0082, 28.9784),
        _memory('c', 41.0082, 28.9784),
        _memory('d', 41.0082, 28.9784),
      ];

      for (final zoom in [12.0, 16.0, 19.0]) {
        final placements = MemoryGridLayout.arrange(memories, zoom: zoom);
        expect(placements, hasLength(1));
        expect(placements.single.isCluster, isTrue);
        expect(placements.single.cellCount, 4);
        expect(placements.single.position.latitude, closeTo(41.0082, 1e-8));
        expect(placements.single.position.longitude, closeTo(28.9784, 1e-8));
      }

      expect(
        memories.every((memory) =>
            memory.latitude == 41.0082 && memory.longitude == 28.9784),
        isTrue,
      );
    });

    test('nearby locations cluster when zoomed out and split when zoomed in', () {
      final memories = [
        _memory('a', 41.0082, 28.9784),
        _memory('b', 41.0082, 28.9814),
      ];

      final cityView = MemoryGridLayout.arrange(memories, zoom: 12.0);
      expect(cityView, hasLength(1));
      expect(cityView.single.isCluster, isTrue);

      final streetView = MemoryGridLayout.arrange(memories, zoom: 18.0);
      expect(streetView, hasLength(2));
      expect(streetView.every((placement) => !placement.isCluster), isTrue);
      for (final placement in streetView) {
        final memory = placement.memory!;
        expect(placement.position.latitude, memory.latitude);
        expect(placement.position.longitude, memory.longitude);
      }
    });

    test('distant locations remain separate at street zoom', () {
      final memories = [
        _memory('kadikoy', 40.9919, 29.0277),
        _memory('besiktas', 41.0432, 29.0057),
      ];

      final placements = MemoryGridLayout.arrange(memories, zoom: 16);

      expect(placements, hasLength(2));
      expect(placements.every((placement) => !placement.isCluster), isTrue);
    });

    test('cluster membership is deterministic regardless of input order', () {
      final memories = [
        _memory('a', 41.0082, 28.9784),
        _memory('b', 41.0082, 28.9785),
        _memory('c', 41.0082, 28.9786),
        _memory('d', 41.0082, 28.9787),
      ];

      List<String> result(Iterable<Memory> input) =>
          MemoryGridLayout.arrange(input, zoom: 16)
              .map((placement) => placement.isCluster
                  ? placement.clusteredMemories.map((m) => m.id).join(',')
                  : placement.memory!.id)
              .toList()
            ..sort();

      expect(result(memories), result(memories.reversed));
    });

    test('a short chain cannot pull a far pin into the same cluster', () {
      final memories = [
        _memory('a', 41.0082, 28.9784),
        _memory('b', 41.0082, 28.9789),
        _memory('c', 41.0082, 28.9794),
      ];

      final placements = MemoryGridLayout.arrange(memories, zoom: 17);
      expect(placements, isNotEmpty);
      expect(placements.expand((placement) => placement.isCluster
          ? placement.clusteredMemories
          : [placement.memory!]).map((m) => m.id).toSet(), hasLength(3));
    });
  });
}
