import 'package:flutter_test/flutter_test.dart';
import 'package:benapp/features/messages/domain/notification_destination.dart';

void main() {
  group('NotificationDestination', () {
    test('routes memory likes to the memory detail', () {
      final result = NotificationDestination.fromNotification({
        'type': 'like',
        'target_type': 'memory',
        'target_id': 42,
        'actor_user_id': 8,
      });

      expect(result.kind, NotificationDestinationKind.memory);
      expect(result.id, 42);
      expect(result.openComments, isFalse);
    });

    test('routes comments and replies to the memory with comment context', () {
      final comment = NotificationDestination.fromNotification({
        'type': 'new_comment',
        'target_type': 'post',
        'target_id': '51',
        'target_comment_id': '501',
      });
      final reply = NotificationDestination.fromNotification({
        'type': 'comment_reply',
        'targetType': 'story',
        'targetId': 52,
        'comment_id': 502,
      });
      final commentLike = NotificationDestination.fromNotification({
        'type': 'comment_like',
        'target_type': 'memory',
        'target_id': 53,
        'target_comment_id': 503,
      });

      expect(comment.kind, NotificationDestinationKind.memory);
      expect(comment.id, 51);
      expect(comment.commentId, 501);
      expect(comment.openComments, isTrue);
      expect(reply.kind, NotificationDestinationKind.memory);
      expect(reply.id, 52);
      expect(reply.commentId, 502);
      expect(reply.openComments, isTrue);
      expect(commentLike.kind, NotificationDestinationKind.memory);
      expect(commentLike.id, 53);
      expect(commentLike.commentId, 503);
      expect(commentLike.openComments, isTrue);
    });

    test('routes follow to actor profile and message to sender conversation', () {
      final follow = NotificationDestination.fromNotification({
        'type': 'follow',
        'actor_user_id': 9,
      });
      final message = NotificationDestination.fromNotification({
        'type': 'message',
        'target_type': 'message',
        'target_id': 9001,
        'actor_user_id': 10,
      });

      expect(follow.kind, NotificationDestinationKind.user);
      expect(follow.id, 9);
      expect(message.kind, NotificationDestinationKind.message);
      expect(message.id, 10);
    });

    test('routes live gifts and announcements to their dedicated destinations', () {
      final gift = NotificationDestination.fromNotification({
        'type': 'live_gift',
        'target_type': 'live',
        'target_id': 77,
      });
      final announcement = NotificationDestination.fromNotification({
        'type': 'announcement',
        'target_type': 'announcement',
        'target_id': 3,
      });

      expect(gift.kind, NotificationDestinationKind.live);
      expect(gift.id, 77);
      expect(
        announcement.kind,
        NotificationDestinationKind.announcement,
      );
    });

    test('routes BEN World event reminders, status and chat to the event', () {
      for (final type in [
        'world_event_reminder',
        'world_event_status',
        'world_event_cancelled',
        'world_event_chat',
      ]) {
        final result = NotificationDestination.fromNotification({
          'type': type,
          'target_type': 'world_event',
          'target_id': 73,
        });
        expect(result.kind, NotificationDestinationKind.worldEvent);
        expect(result.id, 73);
      }
    });

    test('uses unavailable fallback when a required destination ID is missing', () {
      for (final payload in [
        {'type': 'like', 'target_type': 'memory'},
        {'type': 'follow'},
        {'type': 'message'},
        {'type': 'live_gift'},
        {'type': 'comment', 'target_type': 'memory', 'target_id': 0},
      ]) {
        expect(
          NotificationDestination.fromNotification(payload),
          isA<NotificationDestination>(),
        );
        expect(
          NotificationDestination.fromNotification(payload).kind,
          NotificationDestinationKind.unavailable,
        );
      }
    });

    test('does not guess unknown notification types', () {
      final result = NotificationDestination.fromNotification({
        'type': 'system_notice',
        'text': 'An ordinary notice',
      });

      expect(result.kind, NotificationDestinationKind.detail);
      expect(result.id, isNull);
    });
  });
}
