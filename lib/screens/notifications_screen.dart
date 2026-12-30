import 'dart:async';

import 'package:flutter/material.dart';

import '../features/messages/domain/connect_repository_contract.dart';
import '../features/messages/domain/notification_semantics.dart';
import '../services/auth_service.dart';
import '../core/theme/app_tokens.dart';
import '../widgets/ben_cosmic_backdrop.dart';
import '../widgets/ben_surface.dart';
import '../widgets/ben_secondary_bottom_nav.dart';
import '../widgets/ben_sliding_top_bar.dart';

class NotificationsScreen extends StatefulWidget {
  final Future<void> Function(Map<String, dynamic> notification)? onOpenNotification;
  final ConnectRepositoryContract repository;
  final int unreadNotificationCount;
  final ValueChanged<int>? onSelectFeedTab;
  final VoidCallback? onOpenSearch;

  const NotificationsScreen({
    super.key,
    this.onOpenNotification,
    required this.repository,
    this.unreadNotificationCount = 0,
    this.onSelectFeedTab,
    this.onOpenSearch,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen>
    with WidgetsBindingObserver {
  late final ConnectRepositoryContract _repository;
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  bool _refreshing = false;
  Timer? _pollTimer;
  int _unreadCount = 0;
  int _notificationCursor = 0;
  bool _hasLoaded = false;
  bool _refreshAfterCurrentLoad = false;
  bool _isForeground = false;
  bool _openingNotification = false;

  @override
  void initState() {
    super.initState();
    _isForeground = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _repository = widget.repository;
    _unreadCount = widget.unreadNotificationCount;
    _load();
    _startPolling();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    if (!_isForeground) {
      _pollTimer = null;
      return;
    }
    _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && _isForeground && !_refreshing) unawaited(_load());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    _isForeground = state == AppLifecycleState.resumed;
    if (_isForeground) {
      _startPolling();
      if (_refreshing) {
        _refreshAfterCurrentLoad = true;
      } else {
        unawaited(_load());
      }
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _load({bool forceRefresh = false}) async {
    if (_refreshing) return;

    final id = AuthService.currentUser?.id;
    if (id == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    _refreshing = true;
    try {
      if (!_hasLoaded || forceRefresh) {
        final results = await Future.wait([
          _repository.listNotifications(userId: id),
          _repository.unreadNotificationCount(),
        ]);
        final items = (results[0] as List<Map<String, dynamic>>)
          ..sort((a, b) {
            final aId = int.tryParse('${a['id']}') ?? 0;
            final bId = int.tryParse('${b['id']}') ?? 0;
            return bId.compareTo(aId);
          });
        final unreadCount = results[1] as int;
        var cursor = 0;
        for (final item in items) {
          final notificationId = int.tryParse('${item['id']}') ?? 0;
          if (notificationId > cursor) cursor = notificationId;
        }

        if (!mounted) return;
        setState(() {
          _items = items;
          _unreadCount = unreadCount;
          _notificationCursor = cursor;
          _hasLoaded = true;
          _loading = false;
        });
      } else {
        final feed = await _repository.fetchNotificationFeed(
          afterId: _notificationCursor,
          limit: 50,
        );
        final knownIds = _items
            .map((item) => int.tryParse('${item['id']}') ?? 0)
            .toSet();
        final additions = feed.items
            .where((item) {
              final notificationId = int.tryParse('${item['id']}') ?? 0;
              return notificationId > 0 && !knownIds.contains(notificationId);
            })
            .toList()
          ..sort((a, b) {
            final aId = int.tryParse('${a['id']}') ?? 0;
            final bId = int.tryParse('${b['id']}') ?? 0;
            return bId.compareTo(aId);
          });

        if (!mounted) return;
        setState(() {
          if (additions.isNotEmpty) {
            _items = [...additions, ..._items];
          }
          _unreadCount = feed.unreadCount;
          if (feed.nextCursor > _notificationCursor) {
            _notificationCursor = feed.nextCursor;
          }
          _loading = false;
        });
      }
    } catch (_) {
      // Keep the last successful notification list during temporary outages.
      if (mounted) setState(() => _loading = false);
    } finally {
      _refreshing = false;
      if (_refreshAfterCurrentLoad) {
        _refreshAfterCurrentLoad = false;
        if (mounted &&
            _isForeground) {
          scheduleMicrotask(() {
            if (mounted &&
                !_refreshing &&
                _isForeground) {
              unawaited(_load());
            }
          });
        }
      }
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
      await _repository.markNotificationRead(id);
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
      await _repository.markAllNotificationsRead();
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
    // Prevent rapid taps from stacking duplicate destination routes.
    if (_openingNotification) return;
    setState(() => _openingNotification = true);
    try {
      // Navigation must not wait for the read-status request. The write is
      // optimistic and self-recovers if the API is temporarily unavailable.
      unawaited(_markRead(notification));
      if (!mounted) return;
      final callback = widget.onOpenNotification;
      if (callback == null) return;
      Navigator.of(context).pop();
      await callback(notification);
    } finally {
      if (mounted) setState(() => _openingNotification = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    super.dispose();
  }

  IconData _icon(String type) {
    if (NotificationSemantics.isLikeNotification(type)) {
      return Icons.favorite_rounded;
    }
    if (NotificationSemantics.isCommentNotification(type)) {
      return Icons.chat_bubble_rounded;
    }
    return switch (type) {
      'live_gift' => Icons.card_giftcard_rounded,
      'follow' => Icons.person_add_alt_1_rounded,
      'message' => Icons.mail_rounded,
      'announcement' => Icons.campaign_rounded,
      'world_event_reminder' => Icons.event_available_rounded,
      'world_event_status' => Icons.event_available_rounded,
      'world_event_cancelled' => Icons.event_busy_rounded,
      'world_event_chat' => Icons.forum_rounded,
      _ => Icons.notifications_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      bottomNavigationBar: const BENSecondaryBottomNav(),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            BenSlidingTopBar(
              selectedItem: BenSlidingTopBarItem.notifications,
              unreadNotificationCount: _unreadCount,
              onBack: () => Navigator.of(context).maybePop(),
              onSelected: (item) {
                if (item == BenSlidingTopBarItem.notifications) return;
                if (item == BenSlidingTopBarItem.search) {
                  final callback = widget.onOpenSearch;
                  if (callback == null) return;
                  Navigator.of(context).pop();
                  callback();
                  return;
                }
                final callback = widget.onSelectFeedTab;
                if (callback == null) return;
                final index = switch (item) {
                  BenSlidingTopBarItem.community => 0,
                  BenSlidingTopBarItem.following => 1,
                  BenSlidingTopBarItem.forYou => 2,
                  _ => 2,
                };
                Navigator.of(context).pop();
                callback(index);
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 1, 12, 4),
              child: Row(
                children: [
                  const Text(
                    'Bildirimler',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -.3,
                    ),
                  ),
                  const Spacer(),
                  if (_unreadCount > 0)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_unreadCount > 0)
                    IconButton(
                      onPressed: _markAllRead,
                      tooltip: 'Tümünü okundu işaretle',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.done_all_rounded, color: BenTokens.cyanBright),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                children: [
          Positioned.fill(child: BenCosmicBackdrop(dark: dark)),
          if (_loading)
            Center(
              child: CircularProgressIndicator(color: theme.colorScheme.secondary),
            )
          else
            RefreshIndicator(
              color: BenTokens.cyan,
              onRefresh: () => _load(forceRefresh: true),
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
                          child: Material(
                            color: Colors.transparent,
                            child: ListTile(
                            onTap: _openingNotification
                                ? null
                                : () => _openNotification(notification),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                            minLeadingWidth: 44,
                            leading: Container(
                              width: 43,
                              height: 43,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: unread
                                      ? const [BenTokens.gold, BenTokens.panel2, BenTokens.night]
                                      : const [BenTokens.panel2, BenTokens.panel, BenTokens.night],
                                ),
                                border: Border.all(
                                  color: (unread ? BenTokens.cyan : theme.colorScheme.onSurface)
                                      .withValues(alpha: unread ? .55 : .16),
                                ),
                                boxShadow: [
                                  BoxShadow(color: BenTokens.cyan.withValues(alpha: unread ? .20 : .08), blurRadius: 10, offset: const Offset(0, 3)),
                                ],
                              ),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Positioned(top: 5, left: 11, right: 11, child: Container(height: 1, color: Colors.white24)),
                                  Icon(_icon('${notification['type']}'), color: unread ? BenTokens.cyanBright : muted, size: 20,
                                    shadows: const [Shadow(color: BenTokens.cyanShadow, blurRadius: 5)]),
                                ],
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
                          ),
                        );
                      },
                    ),
            ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
