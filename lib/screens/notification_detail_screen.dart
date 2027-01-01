import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';

import '../widgets/ben_secondary_bottom_nav.dart';

/// Full-page fallback for announcements and legacy notifications that do not
/// have a live content destination. Notification taps never open a popup.
class NotificationDetailScreen extends StatelessWidget {
  const NotificationDetailScreen({
    super.key,
    required this.notification,
    this.unavailableMessage,
  });

  final Map<String, dynamic> notification;
  final String? unavailableMessage;

  String get _type => '${notification['type'] ?? 'notification'}';
  String get _message => '${notification['text'] ?? ''}'.trim();

  List<String> get _announcementParts => _message.split('\n');

  String get _title {
    if (_type == 'announcement' && _announcementParts.isNotEmpty) {
      return _announcementParts.first.trim().isEmpty
          ? 'BEN duyurusu'
          : _announcementParts.first.trim();
    }
    return switch (_type) {
      'like' => 'Anın beğenildi',
      'comment' => 'Anına yorum geldi',
      'comment_reply' => 'Yorumuna yanıt geldi',
      'comment_like' => 'Yorumun beğenildi',
      'follow' => 'Yeni takipçi',
      'live_gift' => 'Canlı yayın hediyesi',
      _ => 'Bildirim ayrıntısı',
    };
  }

  String get _body {
    if (_type == 'announcement' && _announcementParts.length > 1) {
      return _announcementParts.skip(1).join('\n').trim();
    }
    return _message;
  }

  IconData get _icon => switch (_type) {
        'announcement' => Icons.campaign_rounded,
        'like' || 'comment_like' => Icons.favorite_rounded,
        'comment' || 'comment_reply' => Icons.chat_bubble_rounded,
        'follow' => Icons.person_add_alt_1_rounded,
        'live_gift' => Icons.card_giftcard_rounded,
        _ => Icons.notifications_active_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final body = _body;
    return BENPageScaffold(
      appBar: BENAppBar(title: const Text('Bildirim')),
      bottomNavigationBar: const BENSecondaryBottomNav(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        children: [
          Center(
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: .12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                _icon,
                size: 29,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            _title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
          ),
          if (body.isNotEmpty) ...[
            const SizedBox(height: 18),
            Text(
              body,
              textAlign: _type == 'announcement'
                  ? TextAlign.start
                  : TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5),
            ),
          ],
          if (unavailableMessage != null) ...[
            const SizedBox(height: 18),
            Text(
              unavailableMessage!,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
          if (notification['created_at'] != null) ...[
            const SizedBox(height: 22),
            Text(
              '${notification['created_at']}',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
        ],
      ),
    );
  }
}
