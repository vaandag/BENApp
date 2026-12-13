/// Shared notification type rules for routing and presentation.
abstract final class NotificationSemantics {
  static const Set<String> likeTypes = <String>{
    'like',
    'post_like',
    'memory_like',
    'comment_like',
  };

  static const Set<String> commentTypes = <String>{
    'comment',
    'new_comment',
    'post_comment',
    'comment_reply',
    'comment_like',
  };

  static const Set<String> memoryTypes = <String>{
    ...likeTypes,
    'comment',
    'new_comment',
    'post_comment',
    'comment_reply',
  };

  static String normalizeTargetType(String value) {
    final normalized = value.trim().toLowerCase();
    return switch (normalized) {
      'post' || 'story' || 'permanent_memory' => 'memory',
      _ => normalized,
    };
  }

  static bool isLikeNotification(String type) =>
      likeTypes.contains(type.trim().toLowerCase());

  static bool isCommentNotification(String type) =>
      commentTypes.contains(type.trim().toLowerCase());

  static bool isMemoryNotification(String type) =>
      memoryTypes.contains(type.trim().toLowerCase());

  static bool opensComments(String type) =>
      isCommentNotification(type);
}
