import '../../../core/paging/cursor_page.dart';

/// Incremental notification feed returned by BEN Connect.
final class NotificationFeed {
  const NotificationFeed({
    required this.page,
    required this.unreadCount,
  });

  final CursorPage<Map<String, dynamic>> page;
  final int unreadCount;

  List<Map<String, dynamic>> get items => page.items;
  int get nextCursor => page.nextCursor;
  bool get hasMore => page.hasMore;

  factory NotificationFeed.fromJson(
    Map<dynamic, dynamic> json, {
    required int limit,
  }) {
    final rawItems = json['items'];
    if (rawItems is! List) {
      throw const FormatException('Bildirim feed öğeleri geçersiz.');
    }

    final nextCursor = int.tryParse('${json['next_cursor'] ?? ''}');
    final unreadCount = int.tryParse('${json['unread_count'] ?? ''}');
    if (nextCursor == null || nextCursor < 0 ||
        unreadCount == null || unreadCount < 0 ||
        limit < 1 || limit > 100) {
      throw const FormatException('Bildirim feed cursor veya sayacı geçersiz.');
    }

    final items = rawItems
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);

    return NotificationFeed(
      page: CursorPage<Map<String, dynamic>>(
        items: items,
        nextCursor: nextCursor,
        hasMore: items.length >= limit,
      ),
      unreadCount: unreadCount,
    );
  }
}
