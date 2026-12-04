/// Orders comment threads for the comments screen.
///
/// When a notification points to a reply, the full ancestor path is moved
/// forward and the exact reply is placed as early as its parent hierarchy
/// allows. Nested replies remain attached to their parent instead of becoming
/// detached items at the end of the list.
List<T> orderCommentThreads<T>({
  required Iterable<T> comments,
  required int? focusCommentId,
  required int? Function(T comment) idOf,
  required int? Function(T comment) parentIdOf,
  required DateTime Function(T comment) createdAtOf,
}) {
  final all = List<T>.of(comments);
  final byId = <int, T>{};
  for (final comment in all) {
    final id = idOf(comment);
    if (id != null) byId[id] = comment;
  }

  // Keep the entire root-to-target path ahead of unrelated sibling threads.
  final focusPath = <int>{};
  var cursor = focusCommentId == null ? null : byId[focusCommentId];
  while (cursor != null) {
    final id = idOf(cursor);
    if (id == null || !focusPath.add(id)) break;
    final parentId = parentIdOf(cursor);
    cursor = parentId == null ? null : byId[parentId];
  }

  bool isOnFocusPath(T comment) {
    final id = idOf(comment);
    return id != null && focusPath.contains(id);
  }

  int compareComments(T a, T b) {
    final aOnPath = isOnFocusPath(a);
    final bOnPath = isOnFocusPath(b);
    if (aOnPath != bOnPath) return aOnPath ? -1 : 1;
    return createdAtOf(a).compareTo(createdAtOf(b));
  }

  final roots = all.where((comment) => parentIdOf(comment) == null).toList()
    ..sort(compareComments);
  final ordered = <T>[];
  final placed = <T>{};

  void appendTree(T comment) {
    if (!placed.add(comment)) return;
    ordered.add(comment);

    final id = idOf(comment);
    if (id == null) return;
    final children = all.where((item) => parentIdOf(item) == id).toList()
      ..sort(compareComments);
    for (final child in children) {
      appendTree(child);
    }
  }

  for (final root in roots) {
    appendTree(root);
  }

  // Preserve disconnected records, but surface the notified orphan first.
  final remaining = all.where((comment) => !placed.contains(comment)).toList()
    ..sort(compareComments);
  for (final comment in remaining) {
    appendTree(comment);
  }

  return ordered;
}
