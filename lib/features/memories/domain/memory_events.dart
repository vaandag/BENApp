import '../../../core/events/app_event.dart';

/// A confirmed lifecycle transition for a server-backed memory.
///
/// Events coordinate other modules; they are not the source of truth. Local
/// drafts do not emit lifecycle events until the server confirms creation.
sealed class MemoryLifecycleEvent extends AppEvent {
  MemoryLifecycleEvent({
    required this.memoryId,
    required this.ownerUserId,
    super.occurredAt,
  });
  final int memoryId;
  final int ownerUserId;
  @override
  int? get accountUserId => ownerUserId;
}

final class MemoryCreated extends MemoryLifecycleEvent {
  MemoryCreated({
    required super.memoryId,
    required super.ownerUserId,
    required this.postType,
    required this.isStory,
    required this.isJournalEntry,
    required this.hasLocation,
    super.occurredAt,
  });
  final String postType;
  final bool isStory;
  final bool isJournalEntry;
  final bool hasLocation;
}

final class MemoryUpdated extends MemoryLifecycleEvent {
  MemoryUpdated({required super.memoryId, required super.ownerUserId, super.occurredAt});
}

final class MemoryDeleted extends MemoryLifecycleEvent {
  MemoryDeleted({required super.memoryId, required super.ownerUserId, super.occurredAt});
}

enum MemoryReactionKind { like, save }

/// A server-confirmed like/save state change by the current account.
final class MemoryReactionChanged extends AppEvent {
  MemoryReactionChanged({
    required this.memoryId,
    required this.actorUserId,
    required this.kind,
    required this.active,
    super.occurredAt,
  });
  final int memoryId;
  final int actorUserId;
  final MemoryReactionKind kind;
  final bool active;
  @override
  int? get accountUserId => actorUserId;
}
