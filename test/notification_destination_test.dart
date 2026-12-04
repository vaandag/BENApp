import 'package:flutter_test/flutter_test.dart';
import 'package:benapp/core/notifications/notification_destination.dart';

void main() {
  group('BenNotificationDestination.fromMap', () {
    test('like notifications open their related memory', () {
      final destination = BenNotificationDestination.fromMap({
        'type': 'like',
        'target_type': 'memory',
        'target_id': 420,
        'actor_user_id': 9,
      });

      expect(destination.kind, BenNotificationDestinationKind.memory);
      expect(destination.id, 420);
      expect(destination.openComments, isFalse);
      expect(destination.commentId, isNull);
    });

    test('comment notifications open the memory and target comment', () {
      for (final type in ['comment', 'comment_reply', 'comment_like']) {
        final destination = BenNotificationDestination.fromMap({
          'type': type,
          'target_type': 'memory',
          'target_id': '420',
          'target_comment_id': '812',
        });

        expect(destination.kind, BenNotificationDestinationKind.memory);
        expect(destination.id, 420);
        expect(destination.commentId, 812);
        expect(destination.openComments, isTrue);
      }
    });

    test('follow uses target user before actor fallback', () {
      final explicit = BenNotificationDestination.fromMap({
        'type': 'follow',
        'target_type': 'user',
        'target_id': '17',
        'actor_user_id': 19,
      });
      final fallback = BenNotificationDestination.fromMap({
        'type': 'follow',
        'actor_user_id': 19,
      });

      expect(explicit.kind, BenNotificationDestinationKind.profile);
      expect(explicit.id, 17);
      expect(fallback.id, 19);
    });

    test('message notifications open the sender conversation', () {
      final explicit = BenNotificationDestination.fromMap({
        'type': 'message',
        'target_type': 'user',
        'target_id': '23',
        'actor_user_id': 24,
      });
      final fallback = BenNotificationDestination.fromMap({
        'type': 'message',
        'actor_user_id': 24,
      });

      expect(explicit.kind, BenNotificationDestinationKind.conversation);
      expect(explicit.id, 23);
      expect(fallback.id, 24);
    });

    test('live gifts open the target live session', () {
      final destination = BenNotificationDestination.fromMap({
        'type': 'live_gift',
        'target_type': 'live',
        'target_id': 77,
      });

      expect(destination.kind, BenNotificationDestinationKind.live);
      expect(destination.id, 77);
    });

    test('announcements open details without requiring a numeric target', () {
      final destination = BenNotificationDestination.fromMap({
        'type': 'announcement',
        'text': 'BEN yenilikleri',
      });

      expect(destination.kind, BenNotificationDestinationKind.announcement);
      expect(destination.isValid, isTrue);
    });

    test('invalid and inaccessible target metadata stays invalid', () {
      final missing = BenNotificationDestination.fromMap({'type': 'like'});
      final malformed = BenNotificationDestination.fromMap({
        'type': 'comment',
        'target_type': 'memory',
        'target_id': 'not-a-number',
      });
      final unknown = BenNotificationDestination.fromMap({'type': 'unknown'});

      expect(missing.kind, BenNotificationDestinationKind.memory);
      expect(missing.id, isNull);
      expect(malformed.openComments, isTrue);
      expect(malformed.id, isNull);
      expect(unknown.kind, BenNotificationDestinationKind.invalid);
      expect(unknown.isValid, isFalse);
    });
  });
}
