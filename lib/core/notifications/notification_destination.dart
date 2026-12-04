enum BenNotificationDestinationKind {
  announcement,
  conversation,
  profile,
  live,
  memory,
  invalid,
}

/// Parsed, validated destination metadata for a BEN notification.
///
/// Keeps routing decisions out of the widget tree so every notification type
/// can be covered by focused unit tests.
class BenNotificationDestination {
  const BenNotificationDestination({
    required this.kind,
    this.id,
    this.commentId,
    this.openComments = false,
  });

  final BenNotificationDestinationKind kind;
  final int? id;
  final int? commentId;
  final bool openComments;

  bool get isValid => kind != BenNotificationDestinationKind.invalid;

  static int? _positiveId(dynamic value) {
    final parsed = int.tryParse('${value ?? ''}');
    return parsed != null && parsed > 0 ? parsed : null;
  }

  factory BenNotificationDestination.fromMap(
    Map<String, dynamic> notification,
  ) {
    final type = '${notification['type'] ?? ''}';
    final targetType = '${notification['target_type'] ?? ''}';
    final targetId = _positiveId(notification['target_id']);
    final actorId = _positiveId(notification['actor_user_id']);
    final commentId = _positiveId(notification['target_comment_id']);

    // Preserve the established routing priority: announcements, messages,
    // profiles, live sessions, then memories.
    if (type == 'announcement' || targetType == 'announcement') {
      return const BenNotificationDestination(
        kind: BenNotificationDestinationKind.announcement,
      );
    }

    if (type == 'message') {
      return BenNotificationDestination(
        kind: BenNotificationDestinationKind.conversation,
        id: targetId ?? actorId,
      );
    }

    if (targetType == 'user' || type == 'follow') {
      return BenNotificationDestination(
        kind: BenNotificationDestinationKind.profile,
        id: targetId ?? (type == 'follow' ? actorId : null),
      );
    }

    if (targetType == 'live' || type == 'live_gift') {
      return BenNotificationDestination(
        kind: BenNotificationDestinationKind.live,
        id: targetId,
      );
    }

    const memoryTypes = {
      'like',
      'comment',
      'comment_reply',
      'comment_like',
    };
    if (targetType == 'memory' || memoryTypes.contains(type)) {
      final opensComments = type == 'comment' ||
          type == 'comment_reply' ||
          type == 'comment_like';
      return BenNotificationDestination(
        kind: BenNotificationDestinationKind.memory,
        id: targetId,
        commentId: opensComments ? commentId : null,
        openComments: opensComments,
      );
    }

    return const BenNotificationDestination(
      kind: BenNotificationDestinationKind.invalid,
    );
  }
}
