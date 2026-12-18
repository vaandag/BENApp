import 'package:benapp/features/memories/domain/local_memory_visibility.dart';
import 'package:benapp/models/memory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.now();

  Memory memory({
    required String id,
    int? ownerId,
    String entryFormat = 'post',
    String postType = 'memory',
    DateTime? expiresAt,
  }) =>
      Memory(
        id: id,
        ownerId: ownerId,
        type: MemoryType.text,
        text: 'Yerel anı $id',
        entryFormat: entryFormat,
        postType: postType,
        expiresAt: expiresAt,
        createdAt: now,
      );

  test('personal memories exclude other and ownerless local records', () {
    final entries = [
      memory(id: 'mine', ownerId: 10),
      memory(id: 'other-account', ownerId: 20),
      memory(id: 'legacy-unowned'),
    ];

    final result = LocalMemoryVisibility.ownedByAccount(
      memories: entries,
      userId: 10,
    );

    expect(result.map((item) => item.id), ['mine']);
    expect(
      LocalMemoryVisibility.ownedByAccount(memories: entries, userId: null),
      isEmpty,
    );
  });

  test('offline feed only exposes non-expired memories owned by active account', () {
    final entries = [
      memory(id: 'mine', ownerId: 10),
      memory(id: 'other-account', ownerId: 20),
      memory(id: 'legacy-unowned'),
      memory(id: 'journal', ownerId: 10, entryFormat: 'journal'),
      memory(
        id: 'expired-story',
        ownerId: 10,
        postType: 'story',
        expiresAt: now.subtract(const Duration(minutes: 1)),
      ),
      memory(
        id: 'active-story',
        ownerId: 10,
        postType: 'story',
        expiresAt: now.add(const Duration(hours: 1)),
      ),
    ];

    final result = LocalMemoryVisibility.offlineFeed(
      memories: entries,
      userId: 10,
    );

    expect(result.map((item) => item.id), ['mine', 'active-story']);
  });

  test('offline feed is empty without a valid authenticated account', () {
    final entries = [memory(id: 'mine', ownerId: 10)];

    expect(
      LocalMemoryVisibility.offlineFeed(memories: entries, userId: null),
      isEmpty,
    );
    expect(
      LocalMemoryVisibility.offlineFeed(memories: entries, userId: 0),
      isEmpty,
    );
  });
}
