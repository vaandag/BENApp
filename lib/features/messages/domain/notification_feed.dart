/// Incremental notification feed returned by BEN Connect.
final class NotificationFeed {
  const NotificationFeed({
    required this.items,
    required this.nextCursor,
    required this.unreadCount,
  });

  final List<Map<String, dynamic>> items;
  final int nextCursor;
  final int unreadCount;

  factory NotificationFeed.fromJson(Map<dynamic, dynamic> json) {
    final rawItems = json['items'];
    if (rawItems is! List) {
      throw const FormatException('Bildirim feed öğeleri geçersiz.');
    }

    final nextCursor = int.tryParse('${json['next_cursor'] ?? ''}');
    final unreadCount = int.tryParse('${json['unread_count'] ?? ''}');
    if (nextCursor == null || nextCursor < 0 ||
        unreadCount == null || unreadCount < 0) {
      throw const FormatException('Bildirim feed cursor veya sayacı geçersiz.');
    }

    final items = rawItems
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);

    return NotificationFeed(
      items: items,
      nextCursor: nextCursor,
      unreadCount: unreadCount,
    );
  }
}
