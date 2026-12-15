import '../../../core/events/app_event_bus.dart';
import '../../../core/paging/cursor_page.dart';
import '../../../models/memory.dart';
import '../domain/memory_events.dart';
import '../domain/memory_map_density.dart';
import '../domain/memory_map_query.dart';
import '../domain/memory_map_repository_contract.dart';
import '../domain/memory_repository_contract.dart';

/// Publishes Core events only after the canonical server repository confirms
/// a memory mutation. The 3D map query contract is forwarded unchanged.
final class EventPublishingMemoryRepository
    implements MemoryRepositoryContract, MemoryMapRepositoryContract {
  EventPublishingMemoryRepository({
    required MemoryRepositoryContract delegate,
    required AppEventBus eventBus,
    required int? Function() currentUserId,
  })  : _delegate = delegate,
        _mapDelegate = delegate as MemoryMapRepositoryContract,
        _eventBus = eventBus,
        _currentUserId = currentUserId;

  final MemoryRepositoryContract _delegate;
  final MemoryMapRepositoryContract _mapDelegate;
  final AppEventBus _eventBus;
  final int? Function() _currentUserId;

  int? get _activeUserId {
    final id = _currentUserId();
    return id != null && id > 0 ? id : null;
  }

  @override
  Future<List<Memory>> list({
    String query = '',
    int? userId,
    String scope = 'mine',
    int limit = 50,
    int? beforeId,
  }) => _delegate.list(
        query: query, userId: userId, scope: scope, limit: limit, beforeId: beforeId,
      );

  @override
  Future<CursorPage<Memory>> listPage({
    String query = '',
    int? userId,
    String scope = 'mine',
    int limit = 50,
    int? beforeId,
  }) => _delegate.listPage(
        query: query, userId: userId, scope: scope, limit: limit, beforeId: beforeId,
      );

  @override
  Future<Memory?> getById(int id) => _delegate.getById(id);

  @override
  Future<void> deleteById(int id) async {
    await _delegate.deleteById(id);
    final ownerUserId = _activeUserId;
    if (ownerUserId == null || id <= 0) return;
    _eventBus.publish(MemoryDeleted(memoryId: id, ownerUserId: ownerUserId));
  }

  @override
  Future<void> update(Memory memory) async {
    await _delegate.update(memory);
    final memoryId = int.tryParse(memory.id);
    final ownerUserId = memory.ownerId ?? _activeUserId;
    if (memoryId == null || memoryId <= 0 || ownerUserId == null || ownerUserId <= 0) return;
    _eventBus.publish(MemoryUpdated(memoryId: memoryId, ownerUserId: ownerUserId));
  }

  @override
  Future<bool> toggleLike(int memoryId) async {
    final active = await _delegate.toggleLike(memoryId);
    final actorUserId = _activeUserId;
    if (memoryId > 0 && actorUserId != null) {
      _eventBus.publish(MemoryReactionChanged(
        memoryId: memoryId, actorUserId: actorUserId,
        kind: MemoryReactionKind.like, active: active,
      ));
    }
    return active;
  }

  @override
  Future<bool> toggleSave(int memoryId) async {
    final active = await _delegate.toggleSave(memoryId);
    final actorUserId = _activeUserId;
    if (memoryId > 0 && actorUserId != null) {
      _eventBus.publish(MemoryReactionChanged(
        memoryId: memoryId, actorUserId: actorUserId,
        kind: MemoryReactionKind.save, active: active,
      ));
    }
    return active;
  }

  @override
  Future<int?> create(Memory memory, {int? userId, String? clientId}) async {
    final memoryId = await _delegate.create(memory, userId: userId, clientId: clientId);
    final ownerUserId = _activeUserId ?? userId ?? memory.ownerId;
    if (memoryId == null || memoryId <= 0 || ownerUserId == null || ownerUserId <= 0) {
      return memoryId;
    }
    _eventBus.publish(MemoryCreated(
      memoryId: memoryId,
      ownerUserId: ownerUserId,
      postType: memory.postType,
      isStory: memory.isStory,
      isJournalEntry: memory.isJournalEntry,
      hasLocation: memory.hasLocation,
    ));
    return memoryId;
  }

  @override
  Future<MemoryMapPage> listMapPage({
    required MemoryMapBounds bounds,
    String postType = 'all',
    String mediaType = 'all',
    int limit = 100,
    int? beforeId,
  }) => _mapDelegate.listMapPage(
        bounds: bounds, postType: postType, mediaType: mediaType,
        limit: limit, beforeId: beforeId,
      );

  @override
  Future<MemoryMapDensity> listDensity({
    required MemoryMapBounds bounds,
    String postType = 'all',
    String mediaType = 'all',
    required double cellSize,
    int limit = 240,
  }) => _mapDelegate.listDensity(
        bounds: bounds, postType: postType, mediaType: mediaType,
        cellSize: cellSize, limit: limit,
      );
}
