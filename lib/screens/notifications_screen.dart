import 'dart:async';

import 'package:flutter/material.dart';

import '../core/network/api_client.dart';
import '../services/auth_service.dart';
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
        _unreadCount = items.where(_isUnread).length;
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
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const Expanded(
              child: Text(
                'Bildirimler',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
            if (_unreadCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primary,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$_unreadCount yeni',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: const BENSecondaryBottomNav(),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: _items.isEmpty
                  ? ListView(
                      children: const [
                        SizedBox(height: 180),
                        Center(child: Text('Henüz bildirimin yok.')),
                      ],
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final notification = _items[index];
                        final unread = _isUnread(notification);
                        final textValue = '${notification['text'] ?? ''}';
                        final isAnnouncement =
                            notification['type'] == 'announcement';
                        final parts = textValue.split(String.fromCharCode(10));
                        final title = isAnnouncement ? parts.first : textValue;
                        final body = isAnnouncement && parts.length > 1
                            ? parts.skip(1).join(String.fromCharCode(10))
                            : null;
                        return ListTile(
                          onTap: () => _openNotification(notification),
                          tileColor: unread
                              ? Theme.of(context).colorScheme.primary.withValues(alpha: .08)
                              : Theme.of(context).colorScheme.surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          leading: CircleAvatar(
                            backgroundColor: unread
                                ? Theme.of(context).colorScheme.primary.withValues(alpha: .16)
                                : null,
                            child: Icon(_icon('${notification['type']}')),
                          ),
                          title: Text(
                            title,
                            style: TextStyle(
                              fontWeight: unread
                                  ? FontWeight.w900
                                  : FontWeight.w600,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (body != null) ...[
                                const SizedBox(height: 4),
                                Text(body),
                              ],
                              const SizedBox(height: 4),
                              Text('${notification['created_at'] ?? ''}'),
                            ],
                          ),
                          trailing: unread
                              ? Icon(
                                  Icons.circle,
                                  size: 9,
                                  color: Theme.of(context).colorScheme.primary,
                                )
                              : null,
                        );
                      },
                    ),
            ),
    );
  }
}
