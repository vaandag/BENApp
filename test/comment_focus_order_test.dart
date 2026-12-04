import 'package:benapp/features/social/domain/comment_focus_order.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Comment = ({
  int id,
  int? parentId,
  DateTime createdAt,
});

List<_Comment> _order(List<_Comment> comments, {int? focusId}) {
  return orderCommentThreads<_Comment>(
    comments: comments,
    focusCommentId: focusId,
    idOf: (comment) => comment.id,
    parentIdOf: (comment) => comment.parentId,
    createdAtOf: (comment) => comment.createdAt,
  );
}

DateTime _time(int minute) => DateTime.utc(2026, 12, 4, 12, minute);

void main() {
  test('notification reply moves its thread and exact reply to the top', () {
    final comments = <_Comment>[
      (id: 10, parentId: null, createdAt: _time(1)),
      (id: 11, parentId: 10, createdAt: _time(2)),
      (id: 12, parentId: 10, createdAt: _time(3)),
      (id: 20, parentId: null, createdAt: _time(0)),
    ];

    final ordered = _order(comments, focusId: 12);

    expect(ordered.map((comment) => comment.id), [10, 12, 11, 20]);
  });

  test('notification targeting a root moves its whole thread to the top', () {
    final comments = <_Comment>[
      (id: 1, parentId: null, createdAt: _time(0)),
      (id: 2, parentId: 1, createdAt: _time(2)),
      (id: 3, parentId: null, createdAt: _time(1)),
    ];

    final ordered = _order(comments, focusId: 3);

    expect(ordered.map((comment) => comment.id), [3, 1, 2]);
  });

  test('unknown notification target preserves chronological thread order', () {
    final comments = <_Comment>[
      (id: 1, parentId: null, createdAt: _time(2)),
      (id: 2, parentId: 1, createdAt: _time(3)),
      (id: 3, parentId: null, createdAt: _time(1)),
    ];

    final ordered = _order(comments, focusId: 999);

    expect(ordered.map((comment) => comment.id), [3, 1, 2]);
  });

  test('nested notification reply keeps every parent before the target', () {
    final comments = <_Comment>[
      (id: 1, parentId: null, createdAt: _time(0)),
      (id: 2, parentId: 1, createdAt: _time(1)),
      (id: 3, parentId: 1, createdAt: _time(2)),
      (id: 4, parentId: 2, createdAt: _time(3)),
      (id: 5, parentId: null, createdAt: _time(0)),
    ];

    final ordered = _order(comments, focusId: 4);

    expect(ordered.map((comment) => comment.id), [1, 2, 4, 3, 5]);
  });

  test('orphaned target comment is still surfaced before other orphans', () {
    final comments = <_Comment>[
      (id: 1, parentId: 90, createdAt: _time(0)),
      (id: 2, parentId: 91, createdAt: _time(1)),
      (id: 3, parentId: null, createdAt: _time(2)),
    ];

    final ordered = _order(comments, focusId: 2);

    expect(ordered.map((comment) => comment.id), [3, 2, 1]);
  });
}
