/// Immutable cursor page shared by BEN feature repositories.
final class CursorPage<T> {
  CursorPage({
    required Iterable<T> items,
    required this.nextCursor,
    required this.hasMore,
  }) : items = List<T>.unmodifiable(items);

  final List<T> items;
  final int nextCursor;
  final bool hasMore;

  /// Adapts an existing ID-cursor endpoint to the shared page contract.
  factory CursorPage.fromItems({
    required Iterable<T> items,
    required int currentCursor,
    required int limit,
    required int Function(T item) cursorOf,
  }) {
    if (currentCursor < 0 || limit < 1 || limit > 100) {
      throw ArgumentError('Cursor sayfalama parametreleri geçersiz.');
    }

    final rows = List<T>.of(items, growable: false);
    final nextCursor = rows.isEmpty ? currentCursor : cursorOf(rows.last);
    if (nextCursor < 0) {
      throw const FormatException('Sayfa cursor değeri negatif olamaz.');
    }

    return CursorPage<T>(
      items: rows,
      nextCursor: nextCursor,
      hasMore: rows.length >= limit,
    );
  }
}