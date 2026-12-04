/// Orders comment threads for the comments screen.
///
/// When a notification points to a reply, its parent thread is moved to the
/// front and the exact reply is placed immediately after the parent. This
/// keeps the notified item visible near the top instead of merely highlighting
/// an item that may remain far down a long reply chain.
List<T> orderCommentThreads<T>({
  required Iterable<T> comments,
  required int? focusCommentId,
  required int? Function(T comment) idOf,
  required int? Function(T comment) parentIdOf,
  required DateTime Function(T comment) createdAtOf,
}) {
  final all = List<T>.of(comments);
  final roots = all.where((comment) => parentIdOf(comment) == null).toList()
    ..sort((a, b) => createdAtOf(a).compareTo(createdAtOf(b)));

  if (focusCommentId != null) {
    T? focused;
    for (final comment in all) {
      if (idOf(comment) == focusCommentId) {
        focused = comment;
        break;
      }
    }

    final rootId = focused == null
        ? null
        : (parentIdOf(focused) ?? idOf(focused));
    if (rootId != null) {
      final rootIndex = roots.indexWhere((comment) => idOf(comment) == rootId);
      if (rootIndex > 0) roots.insert(0, roots.removeAt(rootIndex));
    }
  }

  final ordered = <T>[];
  final placed = <T>{};
  for (final root in roots) {
    ordered.add(root);
    placed.add(root);

    final rootId = idOf(root);
    final replies = all
        .where((comment) => rootId != null && parentIdOf(comment) == rootId)
        .toList()
      ..sort((a, b) {
        final aIsTarget = focusCommentId != null &&
            idOf(a) == focusCommentId;
        final bIsTarget = focusCommentId != null &&
            idOf(b) == focusCommentId;
        if (aIsTarget != bIsTarget) return aIsTarget ? -1 : 1;
        return createdAtOf(a).compareTo(createdAtOf(b));
      });

    ordered.addAll(replies);
    placed.addAll(replies);
  }

  final remaining = all.where((comment) => !placed.contains(comment)).toList()
    ..sort((a, b) => createdAtOf(a).compareTo(createdAtOf(b)));
  if (focusCommentId != null) {
    final targetIndex = remaining.indexWhere(
      (comment) => idOf(comment) == focusCommentId,
    );
    if (targetIndex > 0) {
      remaining.insert(0, remaining.removeAt(targetIndex));
    }
  }
  ordered.addAll(remaining);

  return ordered;
}
