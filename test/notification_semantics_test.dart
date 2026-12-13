import 'package:flutter_test/flutter_test.dart';
import 'package:benapp/features/messages/domain/notification_semantics.dart';

void main() {
  group('NotificationSemantics', () {
    test('normalizes legacy content target aliases', () {
      expect(NotificationSemantics.normalizeTargetType(' POST '), 'memory');
      expect(NotificationSemantics.normalizeTargetType('story'), 'memory');
      expect(
        NotificationSemantics.normalizeTargetType('permanent_memory'),
        'memory',
      );
      expect(NotificationSemantics.normalizeTargetType(' LIVE '), 'live');
      expect(NotificationSemantics.normalizeTargetType(''), '');
    });

    test('recognizes every like and comment notification alias', () {
      for (final type in [
        'like',
        'post_like',
        'memory_like',
        'comment_like',
      ]) {
        expect(NotificationSemantics.isLikeNotification(type), isTrue);
        expect(NotificationSemantics.isMemoryNotification(type), isTrue);
      }

      for (final type in [
        'comment',
        'new_comment',
        'post_comment',
        'comment_reply',
        'comment_like',
      ]) {
        expect(NotificationSemantics.isCommentNotification(type), isTrue);
        expect(NotificationSemantics.opensComments(type), isTrue);
        expect(NotificationSemantics.isMemoryNotification(type), isTrue);
      }
    });

    test('does not treat unrelated notifications as memory comments', () {
      for (final type in ['follow', 'message', 'live_gift', 'announcement']) {
        expect(NotificationSemantics.isMemoryNotification(type), isFalse);
        expect(NotificationSemantics.opensComments(type), isFalse);
        expect(NotificationSemantics.isLikeNotification(type), isFalse);
      }
    });
  });
}
