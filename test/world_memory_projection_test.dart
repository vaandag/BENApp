import 'package:benapp/features/world/domain/world_memory_projection.dart';
import 'package:benapp/models/memory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WorldMemoryProjection', () {
    test('projects only memories with valid coordinates', () {
      final located = Memory.location(
        latitude: 41.0082,
        longitude: 28.9784,
        title: 'Istanbul',
      );
      final withoutLocation = Memory.text(text: 'Konumsuz anı');
      final invalidLatitude = Memory.location(
        latitude: 91,
        longitude: 28.9784,
      );
      final invalidLongitude = Memory.location(
        latitude: 41.0082,
        longitude: 181,
      );
      final nonFinite = Memory.location(
        latitude: double.nan,
        longitude: 28.9784,
      );

      final result = WorldMemoryProjection.locatedMemories([
        located,
        withoutLocation,
        invalidLatitude,
        invalidLongitude,
        nonFinite,
      ]);

      expect(result, hasLength(1));
      expect(result.single.id, located.id);
      expect(() => result.add(withoutLocation), throwsUnsupportedError);
    });

    test('excludes expired stories from the map projection', () {
      final expiredStory = Memory.location(
        latitude: 41.0082,
        longitude: 28.9784,
        postType: 'story',
        expiresAt: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      final permanentMemory = Memory.location(
        latitude: 41.0082,
        longitude: 28.9784,
        postType: 'memory',
      );

      final result = WorldMemoryProjection.locatedMemories([
        expiredStory,
        permanentMemory,
      ]);

      expect(result, hasLength(1));
      expect(result.single.id, permanentMemory.id);
    });
  });
}
