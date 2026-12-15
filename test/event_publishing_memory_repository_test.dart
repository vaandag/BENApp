import 'package:benapp/core/events/app_event_bus.dart';
import 'package:benapp/core/paging/cursor_page.dart';
import 'package:benapp/features/memories/data/event_publishing_memory_repository.dart';
import 'package:benapp/features/memories/domain/memory_events.dart';
import 'package:benapp/features/memories/domain/memory_map_density.dart';
import 'package:benapp/features/memories/domain/memory_map_query.dart';
import 'package:benapp/features/memories/domain/memory_map_repository_contract.dart';
import 'package:benapp/features/memories/domain/memory_repository_contract.dart';
import 'package:benapp/models/memory.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryDelegate
    implements MemoryRepositoryContract, MemoryMapRepositoryContract {
  int? createResult = 501;
  bool likeResult = true;
  bool saveResult = true;
  bool failMutation = false;
  bool mutationCompleted = false;

  void _complete() {
    if (failMutation) throw StateError('mutation failed');
    mutationCompleted = true;
  }

  @override
  Future<int?> create(Memory memory, {int? userId, String? clientId}) async {
    _complete();
    return createResult;
  }

  @override
  Future<void> update(Memory memory) async => _complete();

  @override
  Future<void> deleteById(int id) async => _complete();

  @override
  Future<bool> toggleLike(int memoryId) async {
    _complete();
    return likeResult;
  }

  @override
  Future<bool> toggleSave(int memoryId) async {
    _complete();
    return saveResult;
  }

  @override
  Future<MemoryMapPage> listMapPage({
    required MemoryMapBounds bounds,
    String postType = 'all',
    String mediaType = 'all',
    int limit = 100,
    int? beforeId,
  }) async =>
      MemoryMapPage(
        items: const [],
        totalCount: 0,
        nextCursor: 0,
        hasMore: false,
      );

  @override
  Future<MemoryMapDensity> listDensity({
    required MemoryMapBounds bounds,
    String postType = 'all',
    String mediaType = 'all',
    required double cellSize,
    int limit = 240,
  }) async =>
      MemoryMapDensity(cells: const [], totalCount: 0);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Memory _ownedMemory({
  String id = '11',
  int ownerId = 42,
  String postType = 'memory',
  String entryFormat = 'post',
  double? latitude,
  double? longitude,
}) =>
    Memory(
      id: id,
      ownerId: ownerId,
      type: MemoryType.text,
      title: 'BEN anısı',
      text: 'İlk not',
      postType: postType,
      entryFormat: entryFormat,
      latitude: latitude,
      longitude: longitude,
      createdAt: DateTime(2026, 12, 1),
    );

void main() {
  group('EventPublishingMemoryRepository', () {
    test('publishes MemoryCreated only after a confirmed server ID', () async {
      final events = AppEventBus();
      final delegate = _MemoryDelegate();
      final repository = EventPublishingMemoryRepository(
        delegate: delegate,
        eventBus: events,
        currentUserId: () => 42,
      );
      final received = events.on<MemoryCreated>().first;

      final id = await repository.create(
        _ownedMemory(postType: 'story', latitude: 41.0, longitude: 29.0),
        clientId: 'local-draft-11',
      );

      final event = await received;
      expect(id, 501);
      expect(delegate.mutationCompleted, isTrue);
      expect(event.memoryId, 501);
      expect(event.ownerUserId, 42);
      expect(event.isStory, isTrue);
      expect(event.isJournalEntry, isFalse);
      expect(event.hasLocation, isTrue);
      await events.dispose();
    });

    test('does not publish MemoryCreated when the server returns no ID', () async {
      final events = AppEventBus();
      final delegate = _MemoryDelegate()..createResult = null;
      final repository = EventPublishingMemoryRepository(
        delegate: delegate,
        eventBus: events,
        currentUserId: () => 42,
      );
      var count = 0;
      final subscription = events.on<MemoryCreated>().listen((_) => count++);

      expect(await repository.create(_ownedMemory()), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(count, 0);

      await subscription.cancel();
      await events.dispose();
    });

    test('publishes update and delete only after their repository writes', () async {
      final events = AppEventBus();
      final delegate = _MemoryDelegate();
      final repository = EventPublishingMemoryRepository(
        delegate: delegate,
        eventBus: events,
        currentUserId: () => 42,
      );

      final updatedEvent = events.on<MemoryUpdated>().first;
      await repository.update(_ownedMemory());
      expect(delegate.mutationCompleted, isTrue);
      expect((await updatedEvent).memoryId, 11);

      final deletedEvent = events.on<MemoryDeleted>().first;
      await repository.deleteById(11);
      expect((await deletedEvent).ownerUserId, 42);
      await events.dispose();
    });

    test('publishes the confirmed like and save state for the active account', () async {
      final events = AppEventBus();
      final delegate = _MemoryDelegate()
        ..likeResult = true
        ..saveResult = false;
      final repository = EventPublishingMemoryRepository(
        delegate: delegate,
        eventBus: events,
        currentUserId: () => 42,
      );

      final likeEvent = events.on<MemoryReactionChanged>().first;
      expect(await repository.toggleLike(11), isTrue);
      final like = await likeEvent;
      expect(like.kind, MemoryReactionKind.like);
      expect(like.active, isTrue);
      expect(like.actorUserId, 42);

      final saveEvent = events.on<MemoryReactionChanged>().first;
      expect(await repository.toggleSave(11), isFalse);
      final save = await saveEvent;
      expect(save.kind, MemoryReactionKind.save);
      expect(save.active, isFalse);
      await events.dispose();
    });

    test('failed writes emit no memory events', () async {
      final events = AppEventBus();
      final delegate = _MemoryDelegate()..failMutation = true;
      final repository = EventPublishingMemoryRepository(
        delegate: delegate,
        eventBus: events,
        currentUserId: () => 42,
      );
      var created = 0;
      var updated = 0;
      var deleted = 0;
      final subscriptions = [
        events.on<MemoryCreated>().listen((_) => created++),
        events.on<MemoryUpdated>().listen((_) => updated++),
        events.on<MemoryDeleted>().listen((_) => deleted++),
      ];

      await expectLater(repository.create(_ownedMemory()), throwsStateError);
      await expectLater(repository.update(_ownedMemory()), throwsStateError);
      await expectLater(repository.deleteById(11), throwsStateError);
      await Future<void>.delayed(Duration.zero);

      expect(created, 0);
      expect(updated, 0);
      expect(deleted, 0);
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
      await events.dispose();
    });
  });
}
