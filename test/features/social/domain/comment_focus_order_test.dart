import 'package:flutter_test/flutter_test.dart';
import 'package:ben_app/features/social/domain/comment_focus_order.dart';

class _TestComment {
  final int id;
  final int? parentId;
  final DateTime createdAt;

  const _TestComment(this.id, this.parentId, this.createdAt);
}

void main() {
  group('orderCommentThreads', () {
    final oldest = DateTime.utc(2026, 1, 1);
    final middle = DateTime.utc(2026, 1, 2);
    final newest = DateTime.utc(2026, 1, 3);

    List<int> order(List<_TestComment> comments, int? focusId) {
      return orderCommentThreads<_TestComment>(
        comments: comments,
        focusCommentId: focusId,
        idOf: (comment) => comment.id,
        parentIdOf: (comment) => comment.parentId,
        createdAtOf: (comment) => comment.createdAt,
      ).map((comment) => comment.id).toList();
    }

    test('moves the notified reply thread ahead of unrelated threads', () {
      final comments = [
        _TestComment(10, null, oldest),
        _TestComment(11, 10, middle),
        _TestComment(20, null, middle),
        _TestComment(21, 20, newest),
        _TestComment(22, 21, newest),
      ];

      expect(order(comments, 22), [20, 21, 22, 10, 11]);
    });

    test('keeps chronological thread order when no comment is targeted', () {
      final comments = [
        _TestComment(20, null, middle),
        _TestComment(10, null, oldest),
        _TestComment(21, 20, newest),
      ];

      expect(order(comments, null), [10, 20, 21]);
    });

    test('preserves an orphaned target instead of dropping it', () {
      final comments = [
        _TestComment(10, null, oldest),
        _TestComment(99, 404, newest),
      ];

      expect(order(comments, 99), [10, 99]);
    });
  });
}
