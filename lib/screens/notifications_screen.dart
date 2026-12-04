import 'dart:async';

import 'package:flutter/material.dart';

import '../core/network/api_client.dart';
import '../services/auth_service.dart';
import '../core/theme/app_tokens.dart';
import '../widgets/ben_cosmic_backdrop.dart';
import '../widgets/ben_surface.dart';
import '../widgets/ben_secondary_bottom_nav.dart';

class NotificationsScreen extends StatefulWidget {
  final Future<void> Function(Map<String, dynamic> notification)? onOpenNotification;
  const NotificationsScreen({super.key, this.onOpenNotification});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final ApiClient _api = ApiClient();
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _refreshing = false;
  Timer? _pollTimer;
  int _unreadCount = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && !_refreshing) _load();
    });
  }

  Future<void> _load() async {
    if (_refreshing) return;

    final id = AuthService.currentUser?.id;
    if (id == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    _refreshing = true;
    try {
      final result = await _api.get(
        'notifications',
        query: {'user_id': '$id'},
      );
      int? serverUnreadCount;
      try {
        final unreadResult = await _api.get('notifications/unread-count');
        if (unreadResult is Map) {
          serverUnreadCount = int.tryParse('${unreadResult['count'] ?? 0}');
        }
      } catch (_) {
        // The visible list remains useful when the count endpoint is offline.
      }

      final rows = result is List ? result : <dynamic>[];
      final items = rows
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList()
        ..sort((a, b) {
          final aId = int.tryParse('${a['id']}') ?? 0;
          final bId = int.tryParse('${b['id']}') ?? 0;
          return bId.compareTo(aId);
        });

      if (!mounted) return;
      setState(() {
        _items = items;
        _unreadCount = serverUnreadCount ?? items.where(_isUnread).length;
        _loading = false;
      });
    } catch (_) {
      // Keep the last successful notification list during temporary outages.
      if (mounted) setState(() => _loading = false);
    } finally {
      _refreshing = false;
    }
  }

  bool _isUnread(Map<String, dynamic> item) {
    final value = item['is_read'];
    return value == 0 || value == '0' || value == false;
  }

  Future<void> _markRead(Map<String, dynamic> notification) async {
    if (!_isUnread(notification)) return;
    final id = int.tryParse('${notification['id']}');
    if (id == null || id <= 0) return;

    setState(() {
      _items = _items.map((item) {
        if ('${item['id']}' == '$id') return {...item, 'is_read': 1};
        return item;
      }).toList();
      if (_unreadCount > 0) _unreadCount--;
    });

    try {
      await _api.post('notifications/$id/read');
    } catch (_) {
      // Restore the unread state if the server could not save the change.
      if (!mounted) return;
      setState(() {
        _items = _items.map((item) {
          if ('${item['id']}' == '$id') return {...item, 'is_read': 0};
          return item;
        }).toList();
        _unreadCount++;
      });
    }
  }

  Future<void> _markAllRead() async {
    if (_unreadCount <= 0) return;
    final previousItems = _items;
    final previousUnreadCount = _unreadCount;

    setState(() {
      _items = _items
          .map((item) => {...item, 'is_read': 1})
          .toList(growable: false);
      _unreadCount = 0;
    });

    try {
      await _api.post('notifications/read');
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _items = previousItems;
        _unreadCount = previousUnreadCount;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bildirimler okundu olarak işaretlenemedi. Tekrar dene.'),
        ),
      );
    }
  }

  Future<void> _openNotification(Map<String, dynamic> notification) async {
    await _markRead(notification);
    if (!mounted) return;
    final callback = widget.onOpenNotification;
    if (callback == null) return;
    Navigator.of(context).pop();
    await callback(notification);
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  IconData _icon(String type) {
    return switch (type) {
      'like' => Icons.favorite_rounded,
      'comment' || 'comment_reply' || 'comment_like' => Icons.chat_bubble_rounded,
      'live_gift' => Icons.card_giftcard_rounded,
      'follow' => Icons.person_add_alt_1_rounded,
      'announcement' => Icons.campaign_rounded,
      _ => Icons.notifications_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: (dark ? BenTokens.night : Colors.white).withValues(alpha: .82),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        actions: [
          if (_unreadCount > 0)
            IconButton(
              onPressed: _markAllRead,
              tooltip: 'Tümünü okundu işaretle',
              icon: const Icon(
                Icons.done_all_rounded,
                color: BenTokens.cyanBright,
              ),
            ),
        ],
        title: Row(
          children: [
            const Expanded(
              child: Text(
                'Bildirimler',
                style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: -.35),
              ),
            ),
            if (_unreadCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: BenTokens.cyan.withValues(alpha: dark ? .16 : .11),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: BenTokens.cyan.withValues(alpha: .28)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                        color: BenTokens.cyanBright,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '$_unreadCount yeni',
                      style: TextStyle(
                        color: dark ? BenTokens.cyanBright : BenTokens.ink,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: const BENSecondaryBottomNav(),
      body: Stack(
        children: [
          Positioned.fill(child: BenCosmicBackdrop(dark: dark)),
          if (_loading)
            Center(
              child: CircularProgressIndicator(color: theme.colorScheme.secondary),
            )
          else
            RefreshIndicator(
              color: BenTokens.cyan,
              onRefresh: _load,
              child: _items.isEmpty
                  ? ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      children: [
                        const SizedBox(height: 150),
                        BenSurface(
                          glass: true,
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
                          radius: BorderRadius.circular(24),
                          child: Column(
                            children: [
                              Container(
                                width: 62,
                                height: 62,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: BenTokens.cyan.withValues(alpha: .12),
                                  border: Border.all(color: BenTokens.cyan.withValues(alpha: .22)),
                                ),
                                child: const Icon(
                                  Icons.notifications_none_rounded,
                                  color: BenTokens.cyanBright,
                                  size: 28,
                                ),
                              ),
                              const SizedBox(height: 14),
                              const Text(
                                'Şimdilik sessiz',
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Yeni beğeniler, yorumlar ve bağlantılar burada görünecek.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: theme.colorScheme.onSurface.withValues(alpha: .58),
                                  height: 1.45,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 9),
                      itemBuilder: (context, index) {
                        final notification = _items[index];
                        final unread = _isUnread(notification);
                        final textValue = '${notification['text'] ?? ''}';
                        final isAnnouncement = notification['type'] == 'announcement';
                        final parts = textValue.split(String.fromCharCode(10));
                        final title = isAnnouncement ? parts.first : textValue;
                        final body = isAnnouncement && parts.length > 1
                            ? parts.skip(1).join(String.fromCharCode(10))
                            : null;
                        final muted = theme.colorScheme.onSurface.withValues(alpha: .52);

                        return BenSurface(
                          glass: true,
                          highlighted: unread,
                          padding: EdgeInsets.zero,
                          radius: BorderRadius.circular(19),
                          child: ListTile(
                            onTap: () => _openNotification(notification),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                            minLeadingWidth: 44,
                            leading: Container(
                              width: 43,
                              height: 43,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: unread
                                    ? BenTokens.cyan.withValues(alpha: .16)
                                    : (dark ? Colors.white.withValues(alpha: .055) : BenTokens.ink.withValues(alpha: .045)),
                                border: Border.all(
                                  color: (unread ? BenTokens.cyan : theme.colorScheme.onSurface)
                                      .withValues(alpha: unread ? .25 : .10),
                                ),
                              ),
                              child: Icon(
                                _icon('${notification['type']}'),
                                color: unread ? BenTokens.cyanBright : muted,
                                size: 20,
                              ),
                            ),
                            title: Text(
                              title,
                              maxLines: isAnnouncement ? 2 : 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: unread ? FontWeight.w900 : FontWeight.w700,
                                fontSize: 13,
                                height: 1.3,
                              ),
                            ),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (body != null) ...[
                                  const SizedBox(height: 5),
                                  Text(body, style: TextStyle(color: muted, height: 1.4)),
                                ],
                                const SizedBox(height: 7),
                                Text(
                                  '${notification['created_at'] ?? ''}',
                                  style: TextStyle(color: muted, fontSize: 10, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                            trailing: unread
                                ? Container(
                                    width: 7,
                                    height: 7,
                                    decoration: const BoxDecoration(
                                      color: BenTokens.cyanBright,
                                      shape: BoxShape.circle,
                                    ),
                                  )
                                : null,
                          ),
                        );
                      },
                    ),
            ),
        ],
      ),
    );
  }
}
