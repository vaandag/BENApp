import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import '../widgets/ben_state_panel.dart';
import '../core/theme/app_tokens.dart';

import '../widgets/ben_secondary_bottom_nav.dart';
import '../features/messages/domain/connect_repository_contract.dart';

class AdminAnnouncementHistoryScreen extends StatefulWidget {
  final ConnectRepositoryContract repository;
  final bool showBenBottomNav;

  const AdminAnnouncementHistoryScreen({
    super.key,
    required this.repository,
    this.showBenBottomNav = true,
  });

  @override
  State<AdminAnnouncementHistoryScreen> createState() =>
      _AdminAnnouncementHistoryScreenState();
}

class _AdminAnnouncementHistoryScreenState
    extends State<AdminAnnouncementHistoryScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.repository.listAdminAnnouncements(limit: 50);
      if (!mounted) return;
      setState(() {
        _items = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  String _audience(Map<String, dynamic> item) {
    if (item['audience'] == 'all') {
      return 'Tüm kullanıcılar · ${item['recipient_count'] ?? 0} alıcı';
    }
    final username = '${item['target_username'] ?? ''}'.trim();
    final targetId = '${item['target_user_id'] ?? ''}';
    if (username.isNotEmpty) return '@$username';
    return 'Kullanıcı #$targetId';
  }

  @override
  Widget build(BuildContext context) {
    return BENPageScaffold(
      showBottomNavigation: widget.showBenBottomNav,
      bottomNavigationBar: widget.showBenBottomNav ? const BENSecondaryBottomNav() : null,
      appBar: BENAppBar(
        title: const Text(
          'Duyuru geçmişi',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? BenStatePanel(
                  icon: Icons.history_rounded,
                  title: 'Duyuru geçmişi yüklenemedi.',
                  message: _error!,
                  actionLabel: 'Tekrar dene',
                  onAction: _load,
                  isError: true,
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: _items.isEmpty
                      ? ListView(
                          physics: const AlwaysScrollableScrollPhysics(),
                          children: const [
                            SizedBox(height: BenTokens.space16),
                            BenStatePanel(
                              icon: Icons.campaign_outlined,
                              title: 'Henüz gönderilmiş duyuru yok.',
                              message:
                                  'Gönderdiğin duyurular burada tek bir geçmişte listelenecek.',
                              compact: true,
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
                          itemCount: _items.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final item = _items[index];
                            final count = int.tryParse(
                                  '${item['recipient_count'] ?? 0}',
                                ) ??
                                0;
                            return Card(
                              child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.campaign_rounded,
                                          color: BenTokens.cyan,
                                        ),
                                        const SizedBox(width: 9),
                                        Expanded(
                                          child: Text(
                                            '${item['title'] ?? 'BEN duyurusu'}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w900,
                                              fontSize: 16,
                                            ),
                                          ),
                                        ),
                                        Text('#${item['id'] ?? ''}'),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text('${item['body'] ?? ''}'),
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        Chip(
                                          avatar: const Icon(
                                            Icons.people_alt_outlined,
                                            size: 16,
                                          ),
                                          label: Text(_audience(item)),
                                        ),
                                        Chip(
                                          avatar: const Icon(
                                            Icons.send_rounded,
                                            size: 15,
                                          ),
                                          label: Text('$count gönderim'),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Gönderen: @${item['admin_username'] ?? 'yönetici'}'
                                      '  ·  ${item['created_at'] ?? ''}',
                                      style: Theme.of(context).textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
    );
  }
}
