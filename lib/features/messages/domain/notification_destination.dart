import 'notification_semantics.dart';

enum NotificationDestinationKind {
  announcement,
  message,
  user,
  live,
  worldEvent,
  memory,
  detail,
  unavailable,
}

/// Pure interpretation of notification payloads before screen navigation.
///
/// Notification producers may use legacy aliases for target type/ID. Keeping
/// the rules here makes them independently testable and prevents navigation
/// code from guessing which entity an ID belongs to.
final class NotificationDestination {
  const NotificationDestination({
    required this.kind,
    this.id,
    this.commentId,
    this.openComments = false,
  });

  final NotificationDestinationKind kind;
  final int? id;
  final int? commentId;
  final bool openComments;

  static int? _readPositiveId(Iterable<Object?> values) {
    for (final value in values) {
      final parsed = int.tryParse(value?.toString().trim() ?? '');
      if (parsed != null && parsed > 0) return parsed;
    }
    return null;
  }

  factory NotificationDestination.fromNotification(
    Map<String, dynamic> notification,
  ) {
    final type = (notification['type']?.toString() ?? '').trim().toLowerCase();
    final rawTargetType =
        (notification['target_type']?.toString() ??
                notification['targetType']?.toString() ??
                '')
            .trim()
            .toLowerCase();
    final targetType = NotificationSemantics.normalizeTargetType(rawTargetType);

    final targetId = _readPositiveId([
      notification['target_id'],
      notification['targetId'],
      notification['memory_id'],
      notification['target_memory_id'],
      notification['post_id'],
      notification['target_post_id'],
      notification['memoryId'],
      notification['postId'],
      notification['content_id'],
      notification['entity_id'],
    ]);
    final actorId = _readPositiveId([
      notification['actor_user_id'],
      notification['actorId'],
    ]);
    final commentId = _readPositiveId([
      notification['target_comment_id'],
      notification['comment_id'],
      notification['targetCommentId'],
    ]);

    if (type == 'announcement' || targetType == 'announcement') {
      return const NotificationDestination(
        kind: NotificationDestinationKind.announcement,
      );
    }

    if (type == 'message') {
      final conversationUserId = actorId ?? targetId;
      return NotificationDestination(
        kind: conversationUserId == null
            ? NotificationDestinationKind.unavailable
            : NotificationDestinationKind.message,
        id: conversationUserId,
      );
    }

    if (targetType == 'user' || type == 'follow') {
      final userId = targetId ?? (type == 'follow' ? actorId : null);
      return NotificationDestination(
        kind: userId == null
            ? NotificationDestinationKind.unavailable
            : NotificationDestinationKind.user,
        id: userId,
      );
    }

    if (targetType == 'world_event' || type.startsWith('world_event_')) {
      return NotificationDestination(
        kind: targetId == null
            ? NotificationDestinationKind.unavailable
            : NotificationDestinationKind.worldEvent,
        id: targetId,
      );
    }

    if (targetType == 'live' || type == 'live_gift') {
      return NotificationDestination(
        kind: targetId == null
            ? NotificationDestinationKind.unavailable
            : NotificationDestinationKind.live,
        id: targetId,
      );
    }

    if (targetType == 'memory' ||
        NotificationSemantics.isMemoryNotification(type)) {
      return NotificationDestination(
        kind: targetId == null
            ? NotificationDestinationKind.unavailable
            : NotificationDestinationKind.memory,
        id: targetId,
        commentId: commentId,
        openComments: NotificationSemantics.opensComments(type),
      );
    }

    return const NotificationDestination(
      kind: NotificationDestinationKind.detail,
    );
  }
}
