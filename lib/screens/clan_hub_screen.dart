import 'dart:async';

import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import '../widgets/ben_state_panel.dart';
import '../widgets/ben_surface.dart';

import '../core/theme/app_tokens.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../services/auth_service.dart';
import 'clan_activities_screen.dart';

class ClanHubScreen extends StatefulWidget {
  const ClanHubScreen({super.key, required this.repository});

  final SocialRepositoryContract repository;

  @override
  State<ClanHubScreen> createState() => _ClanHubScreenState();
}

class _ClanHubScreenState extends State<ClanHubScreen> {
  final TextEditingController _search = TextEditingController();
  List<Map<String, dynamic>> _clans = const [];
  String _scope = 'all';
  bool _loading = true;
  bool _creating = false;
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadClans();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadClans({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final clans = await widget.repository.listClans(
        query: _search.text.trim(),
        scope: _scope,
      );
      if (!mounted) return;
      setState(() {
        _clans = clans;
        _loading = false;
        _error = null;
        _searching = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _searching = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _openClan(Map<String, dynamic> clan) async {
    final id = _asInt(clan['id']);
    if (id <= 0) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ClanDetailScreen(
          repository: widget.repository,
          clanId: id,
        ),
      ),
    );
    if (mounted) await _loadClans(silent: true);
  }

  Future<void> _joinClan(Map<String, dynamic> clan) async {
    final id = _asInt(clan['id']);
    if (id <= 0) return;
    try {
      final result = await widget.repository.joinClan(id);
      if (!mounted) return;
      final pending = result['status'] == 'pending';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            pending
                ? 'Katılım isteğin yöneticilere gönderildi.'
                : 'Klana katıldın. Hoş geldin!',
          ),
        ),
      );
      await _loadClans(silent: true);
      if (!pending && mounted) await _openClan(clan);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(error))),
      );
    }
  }

  Future<void> _createClan() async {
    if (_creating) return;
    final values = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _CreateClanSheet(),
    );
    if (values == null || !mounted) return;

    setState(() => _creating = true);
    try {
      final clan = await widget.repository.createClan(
        name: values['name'] ?? '',
        description: values['description'] ?? '',
        category: values['category'] ?? 'Genel',
        joinPolicy: values['join_policy'] ?? 'open',
      );
      if (!mounted) return;
      setState(() => _scope = 'mine');
      await _loadClans();
      final id = _asInt(clan['id']);
      if (id > 0 && mounted) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ClanDetailScreen(
              repository: widget.repository,
              clanId: id,
            ),
          ),
        );
        if (mounted) await _loadClans(silent: true);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_friendlyError(error))),
      );
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [BenTokens.panel2, BenTokens.night2],
              ),
              border: Border.all(color: BenTokens.cyan.withValues(alpha: .22)),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: BenTokens.cyan.withValues(alpha: .13),
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: BenTokens.cyan.withValues(alpha: .30),
                    ),
                  ),
                  child: const Icon(
                    Icons.shield_moon_rounded,
                    color: BenTokens.cyan,
                    size: 25,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'BEN Klanları',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 16,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Ortak ilgi alanlarında bir araya gel, birlikte keşfet.',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 10.5,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _creating ? null : _createClan,
                  tooltip: 'Klan oluştur',
                  style: IconButton.styleFrom(
                    backgroundColor: BenTokens.cyan,
                    foregroundColor: BenTokens.ink,
                  ),
                  icon: _creating
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: BenTokens.ink,
                          ),
                        )
                      : const Icon(Icons.add_rounded),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 9),
          child: TextField(
            controller: _search,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _loadClans(),
            onChanged: (_) {
              if (_searching) return;
              _searching = true;
              Future<void>.delayed(const Duration(milliseconds: 450), () {
                if (!mounted || !_searching) return;
                _loadClans();
              });
            },
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Klan veya ilgi alanı ara',
              prefixIcon: const Icon(Icons.search_rounded, size: 19),
              suffixIcon: IconButton(
                tooltip: 'Aramayı temizle',
                onPressed: () {
                  _search.clear();
                  _loadClans();
                },
                icon: const Icon(Icons.close_rounded, size: 17),
              ),
              filled: true,
              fillColor: BenTokens.panel,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: BorderSide(
                  color: BenTokens.cyan.withValues(alpha: .16),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(15),
                borderSide: BorderSide(
                  color: BenTokens.cyan.withValues(alpha: .16),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: Row(
            children: [
              _ClanScopeChip(
                label: 'Keşfet',
                selected: _scope == 'all',
                icon: Icons.explore_rounded,
                onTap: () {
                  if (_scope == 'all') return;
                  setState(() => _scope = 'all');
                  _loadClans();
                },
              ),
              const SizedBox(width: 8),
              _ClanScopeChip(
                label: 'Klanlarım',
                selected: _scope == 'mine',
                icon: Icons.groups_rounded,
                onTap: () {
                  if (_scope == 'mine') return;
                  setState(() => _scope = 'mine');
                  _loadClans();
                },
              ),
              const Spacer(),
              Text(
                '${_clans.length} klan',
                style: const TextStyle(
                  color: Colors.white54,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: BenTokens.cyan),
                )
              : _error != null
                  ? _ClanLoadError(
                      message: _friendlyError(_error!),
                      onRetry: _loadClans,
                    )
                  : RefreshIndicator(
                      color: BenTokens.cyan,
                      backgroundColor: BenTokens.panel,
                      onRefresh: _loadClans,
                      child: _clans.isEmpty
                          ? _emptyState()
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(14, 2, 14, 24),
                              physics: const AlwaysScrollableScrollPhysics(),
                              itemCount: _clans.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 9),
                              itemBuilder: (context, index) {
                                final clan = _clans[index];
                                return _ClanTile(
                                  clan: clan,
                                  onTap: () => _openClan(clan),
                                  onJoin: () => _joinClan(clan),
                                );
                              },
                            ),
                    ),
        ),
      ],
    );
  }

  Widget _emptyState() => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(24, 36, 24, 30),
        children: [
          BenStatePanel(
            icon: _scope == 'mine'
                ? Icons.groups_2_outlined
                : Icons.travel_explore_rounded,
            title: _scope == 'mine'
                ? 'Henüz bir klana katılmadın'
                : 'Henüz burada klan yok',
            message: _scope == 'mine'
                ? 'İlgi alanına uygun bir klan keşfet veya kendi klanını kur.'
                : 'İlk klanı sen oluştur ve topluluğunu bir araya getir.',
            actionLabel: _scope == 'mine'
                ? 'Klanları keşfet'
                : 'İlk klanı oluştur',
            actionIcon: _scope == 'mine'
                ? Icons.explore_rounded
                : Icons.add_rounded,
            onAction: _scope == 'mine'
                ? () {
                    setState(() => _scope = 'all');
                    _loadClans();
                  }
                : _createClan,
          ),
        ],
      );
}

class _ClanScopeChip extends StatelessWidget {
  const _ClanScopeChip({
    required this.label,
    required this.selected,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: selected
            ? BenTokens.cyan.withValues(alpha: .16)
            : BenTokens.panel,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? BenTokens.cyan.withValues(alpha: .55)
                    : BenTokens.line,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: selected ? BenTokens.cyan : Colors.white60,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? BenTokens.cyan : Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _ClanTile extends StatelessWidget {
  const _ClanTile({
    required this.clan,
    required this.onTap,
    required this.onJoin,
  });

  final Map<String, dynamic> clan;
  final VoidCallback onTap;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final name = clan['name']?.toString() ?? 'BEN Klanı';
    final description = clan['description']?.toString() ?? '';
    final category = clan['category']?.toString() ?? 'Genel';
    final members = _asInt(clan['member_count']);
    final policy = clan['join_policy']?.toString() ?? 'open';
    final status = clan['membership_status']?.toString();
    final owner = clan['owner'] is Map
        ? Map<String, dynamic>.from(clan['owner'] as Map)
        : <String, dynamic>{};
    final isMember = status == 'active';
    final isPending = status == 'pending';

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(BenTokens.radiusMd),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BenTokens.radiusMd),
        child: BenSurface(
          padding: const EdgeInsets.all(BenTokens.space3),
          radius: const BorderRadius.all(
            Radius.circular(BenTokens.radiusMd),
          ),
          highlighted: isMember,
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: BenTokens.cyan.withValues(alpha: .10),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: BenTokens.cyan.withValues(alpha: .25),
                  ),
                ),
                child: Icon(
                  _categoryIcon(category),
                  color: BenTokens.cyan,
                  size: 25,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        if (isMember)
                          const _ClanPill(label: 'ÜYESİN', color: BenTokens.cyan)
                        else if (isPending)
                          const _ClanPill(
                            label: 'İSTEK BEKLİYOR',
                            color: BenTokens.gold,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      description.isEmpty ? 'Bu klan yeni keşifler için bir araya geliyor.' : description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 10.5,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        Text(
                          category.toUpperCase(),
                          style: const TextStyle(
                            color: BenTokens.cyan,
                            fontSize: 8,
                            letterSpacing: .55,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(
                          Icons.people_alt_outlined,
                          color: Colors.white54,
                          size: 12,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          '$members üye',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(
                          policy == 'approval'
                              ? Icons.verified_user_outlined
                              : Icons.lock_open_rounded,
                          color: Colors.white54,
                          size: 11,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          policy == 'approval' ? 'Onaylı' : 'Açık',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ),
                    if (owner['username'] != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        'Kurucu @${owner['username']}',
                        style: const TextStyle(
                          color: Colors.white38,
                          fontSize: 9,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (status == null)
                IconButton(
                  tooltip: policy == 'approval' ? 'Katılım isteği gönder' : 'Klana katıl',
                  onPressed: onJoin,
                  style: IconButton.styleFrom(
                    backgroundColor: BenTokens.cyan.withValues(alpha: .12),
                    foregroundColor: BenTokens.cyan,
                  ),
                  icon: Icon(
                    policy == 'approval'
                        ? Icons.person_add_alt_1_rounded
                        : Icons.add_rounded,
                  ),
                )
              else
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Colors.white38,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClanPill extends StatelessWidget {
  const _ClanPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: color.withValues(alpha: .32)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 9,
            letterSpacing: .3,
            fontWeight: FontWeight.w900,
          ),
        ),
      );
}

class ClanDetailScreen extends StatefulWidget {
  const ClanDetailScreen({
    super.key,
    required this.repository,
    required this.clanId,
  });

  final SocialRepositoryContract repository;
  final int clanId;

  @override
  State<ClanDetailScreen> createState() => _ClanDetailScreenState();
}

class _ClanDetailScreenState extends State<ClanDetailScreen> {
  Map<String, dynamic>? _clan;
  bool _loading = true;
  String? _error;
  bool _joining = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _loadClan();
  }

  Future<void> _loadClan() async {
    try {
      final result = await widget.repository.getClan(widget.clanId);
      if (!mounted) return;
      setState(() {
        _clan = result;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _friendlyError(error);
      });
    }
  }

  Future<void> _join() async {
    if (_joining) return;
    setState(() => _joining = true);
    try {
      final response = await widget.repository.joinClan(widget.clanId);
      await _loadClan();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            response['status'] == 'pending'
                ? 'Katılım isteğin gönderildi.'
                : 'Klana katıldın.',
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  Future<void> _leave() async {
    final status = _clan?['membership_status']?.toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: BenTokens.panel,
        title: Text(status == 'pending'
            ? 'Katılım isteğini iptal et?'
            : 'Klandan ayrıl?'),
        content: Text(status == 'pending'
            ? 'Bu klana gönderdiğin bekleyen istek silinecek.'
            : 'Klan sohbetine ve üyelere erişimin sona erecek.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Ayrıl'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _leaving = true);
    try {
      await widget.repository.leaveClan(widget.clanId);
      if (!mounted) return;
      Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  Future<void> _closeClan() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: BenTokens.panel,
        title: const Text('Klanı kapat?'),
        content: const Text(
          'Klan, üyelikler ve klan sohbeti kalıcı olarak silinecek. Bu işlem geri alınamaz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(
              backgroundColor: BenTokens.danger,
            ),
            child: const Text('Klanı kapat'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _leaving = true);
    try {
      await widget.repository.closeClan(widget.clanId);
      if (!mounted) return;
      Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final clan = _clan;
    final role = clan?['membership_role']?.toString();
    final status = clan?['membership_status']?.toString();
    final isMember = status == 'active';
    final isManager = isMember && (role == 'owner' || role == 'admin');
    final members = clan?['members'] is List
        ? (clan!['members'] as List).whereType<Map>().map(
            (member) => Map<String, dynamic>.from(member),
          ).toList(growable: false)
        : const <Map<String, dynamic>>[];
    final tabs = isMember
        ? <Widget>[
            const Tab(icon: Icon(Icons.forum_outlined), text: 'Sohbet'),
            const Tab(icon: Icon(Icons.groups_outlined), text: 'Üyeler'),
            const Tab(icon: Icon(Icons.event_available_outlined), text: 'Etkinlikler'),
            if (isManager)
              Tab(
                icon: const Icon(Icons.manage_accounts_outlined),
                text: _asInt(clan?['pending_count']) > 0
                    ? 'Yönetim · ${_asInt(clan?['pending_count'])}'
                    : 'Yönetim',
              ),
          ]
        : const <Widget>[
            Tab(icon: Icon(Icons.info_outline_rounded), text: 'Klan'),
            Tab(icon: Icon(Icons.groups_outlined), text: 'Üyeler'),
          ];

    return DefaultTabController(
      length: tabs.length,
      child: BENPageScaffold(
      showBottomNavigation: false,
      backgroundColor: BenTokens.night,
      appBar: BENAppBar(
        backgroundColor: BenTokens.night,
        title: Text(
          clan?['name']?.toString() ?? 'Klan',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        actions: [
          if (isMember && role == 'owner')
            IconButton(
              tooltip: 'Klanı kapat',
              onPressed: _leaving ? null : _closeClan,
              icon: _leaving
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.delete_outline_rounded),
            )
          else if ((isMember && role != 'owner') || status == 'pending')
            IconButton(
              tooltip: status == 'pending'
                  ? 'Katılım isteğini iptal et'
                  : 'Klandan ayrıl',
              onPressed: _leaving ? null : _leave,
              icon: _leaving
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      status == 'pending'
                          ? Icons.cancel_outlined
                          : Icons.logout_rounded,
                    ),
            ),
          const SizedBox(width: 4),
        ],
        bottom: _loading || _error != null
            ? null
            : TabBar(
                tabs: tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                indicatorColor: BenTokens.cyan,
                labelColor: BenTokens.cyan,
                unselectedLabelColor: Colors.white60,
              ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: BenTokens.cyan))
          : _error != null
              ? _ClanLoadError(message: _error!, onRetry: _loadClan)
              : _buildDetails(clan!, members, isMember, isManager, status),
      ),
    );
  }

  Widget _buildDetails(
    Map<String, dynamic> clan,
    List<Map<String, dynamic>> members,
    bool isMember,
    bool isManager,
    String? status,
  ) {
    final role = clan['membership_role']?.toString();
    final header = _ClanDetailHeader(clan: clan);
    if (!isMember) {
      return Column(
        children: [
          header,
          Expanded(
            child: TabBarView(
              children: [
                _ClanAboutPanel(clan: clan),
                _ClanMembersPanel(
                  members: members,
                  manager: false,
                  owner: false,
                  currentUserId: AuthService.currentUser?.id ?? 0,
                  onRemove: null,
                  onSetRole: null,
                ),
              ],
            ),
          ),
          _ClanJoinFooter(
            status: status,
            policy: clan['join_policy']?.toString() ?? 'open',
            loading: _joining,
            onJoin: _join,
          ),
        ],
      );
    }

    return Column(
      children: [
        header,
        Expanded(
          child: TabBarView(
            children: [
              ClanChatPanel(
                repository: widget.repository,
                clanId: widget.clanId,
              ),
              _ClanMembersPanel(
                members: members,
                manager: isManager,
                owner: role == 'owner',
                currentUserId: AuthService.currentUser?.id ?? 0,
                onRemove: _removeMember,
                onSetRole: _setMemberRole,
              ),
              ClanActivitiesPanel(
                repository: widget.repository,
                clanId: widget.clanId,
                isManager: isManager,
              ),
              if (isManager)
                _ClanRequestsPanel(
                  repository: widget.repository,
                  clanId: widget.clanId,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _setMemberRole(int userId, String role) async {
    try {
      await widget.repository.setClanMemberRole(
        clanId: widget.clanId,
        userId: userId,
        role: role,
      );
      await _loadClan();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyError(error))),
        );
      }
    }
  }

  Future<void> _removeMember(int userId) async {
    try {
      await widget.repository.removeClanMember(
        clanId: widget.clanId,
        userId: userId,
      );
      await _loadClan();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyError(error))),
        );
      }
    }
  }
}

class _ClanDetailHeader extends StatelessWidget {
  const _ClanDetailHeader({required this.clan});

  final Map<String, dynamic> clan;

  @override
  Widget build(BuildContext context) {
    final category = clan['category']?.toString() ?? 'Genel';
    final owner = clan['owner'] is Map
        ? Map<String, dynamic>.from(clan['owner'] as Map)
        : <String, dynamic>{};
    final members = _asInt(clan['member_count']);
    final policy = clan['join_policy']?.toString() ?? 'open';

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 9),
      child: BenSurface(
        padding: const EdgeInsets.all(16),
        radius: const BorderRadius.all(Radius.circular(BenTokens.radiusLg)),
        customDecoration: BoxDecoration(
          borderRadius: const BorderRadius.all(Radius.circular(BenTokens.radiusLg)),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [BenTokens.panel2, BenTokens.night2],
        ),
        border: Border.all(color: BenTokens.cyan.withValues(alpha: .22)),
      ),
      child: Row(
        children: [
          Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(17),
              color: BenTokens.cyan.withValues(alpha: .12),
              border: Border.all(color: BenTokens.cyan.withValues(alpha: .36)),
            ),
            child: Icon(_categoryIcon(category), color: BenTokens.cyan, size: 28),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  clan['name']?.toString() ?? 'BEN Klanı',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 9,
                  runSpacing: 4,
                  children: [
                    Text(
                      category,
                      style: const TextStyle(
                        color: BenTokens.cyan,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '$members üye',
                      style: const TextStyle(color: Colors.white60, fontSize: 9),
                    ),
                    Text(
                      policy == 'approval' ? 'Katılım onaylı' : 'Açık katılım',
                      style: const TextStyle(color: Colors.white60, fontSize: 9),
                    ),
                  ],
                ),
                if (owner['username'] != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Kurucu @${owner['username']}',
                    style: const TextStyle(color: Colors.white38, fontSize: 9),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }
}

class _ClanAboutPanel extends StatelessWidget {
  const _ClanAboutPanel({required this.clan});

  final Map<String, dynamic> clan;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(18, 15, 18, 24),
        children: [
          BenSurface(
            padding: const EdgeInsets.all(BenTokens.space4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Klan hakkında',
                  style: TextStyle(
                    color: BenTokens.white,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: BenTokens.space2),
                Text(
                  clan['description']?.toString().isNotEmpty == true
                      ? clan['description'].toString()
                      : 'Bu klan ortak ilgi alanları etrafında bir araya geliyor.',
                  style: const TextStyle(
                    color: BenTokens.white,
                    height: 1.5,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: BenTokens.space3),
          const BenSurface(
            padding: EdgeInsets.all(BenTokens.space4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Klan düzeni',
                  style: TextStyle(
                    color: BenTokens.white,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: BenTokens.space2),
                Text(
                  'Üyeler klan sohbetinde iletişim kurabilir. Kurucu ve yöneticiler katılım isteklerini yönetebilir.',
                  style: TextStyle(
                    color: BenTokens.muted,
                    height: 1.45,
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
}

class _ClanJoinFooter extends StatelessWidget {
  const _ClanJoinFooter({
    required this.status,
    required this.policy,
    required this.loading,
    required this.onJoin,
  });

  final String? status;
  final String policy;
  final bool loading;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    final pending = status == 'pending';
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: loading || pending ? null : onJoin,
            icon: loading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(
                    pending
                        ? Icons.hourglass_top_rounded
                        : policy == 'approval'
                            ? Icons.person_add_alt_1_rounded
                            : Icons.group_add_rounded,
                  ),
            label: Text(
              pending
                  ? 'Katılım isteği bekliyor'
                  : policy == 'approval'
                      ? 'Katılım isteği gönder'
                      : 'Klana katıl',
            ),
          ),
        ),
      ),
    );
  }
}

class ClanChatPanel extends StatefulWidget {
  const ClanChatPanel({
    super.key,
    required this.repository,
    required this.clanId,
  });

  final SocialRepositoryContract repository;
  final int clanId;

  @override
  State<ClanChatPanel> createState() => _ClanChatPanelState();
}

class _ClanChatPanelState extends State<ClanChatPanel> {
  final TextEditingController _message = TextEditingController();
  List<Map<String, dynamic>> _messages = const [];
  Timer? _poll;
  bool _loading = true;
  bool _sending = false;
  bool _requesting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadMessages();
    _poll = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _loadMessages(silent: true),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    _message.dispose();
    super.dispose();
  }

  Future<void> _loadMessages({bool silent = false}) async {
    if (_requesting) return;
    _requesting = true;
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final messages = await widget.repository.listClanMessages(widget.clanId);
      if (!mounted) return;
      setState(() {
        _messages = messages;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (!silent) _error = _friendlyError(error);
      });
    } finally {
      _requesting = false;
    }
  }

  Future<void> _send() async {
    final body = _message.text.trim();
    if (_sending || body.isEmpty) return;
    setState(() => _sending = true);
    try {
      await widget.repository.sendClanMessage(
        clanId: widget.clanId,
        body: body,
      );
      _message.clear();
      await _loadMessages(silent: true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: BenTokens.cyan),
                )
              : _error != null
                  ? _ClanLoadError(
                      message: _error!,
                      onRetry: _loadMessages,
                    )
                  : RefreshIndicator(
                      color: BenTokens.cyan,
                      onRefresh: _loadMessages,
                      child: _messages.isEmpty
                          ? ListView(
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.all(28),
                              children: const [
                                Icon(
                                  Icons.forum_outlined,
                                  color: BenTokens.cyan,
                                  size: 36,
                                ),
                                SizedBox(height: 10),
                                Text(
                                  'Klan sohbetini başlat',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                SizedBox(height: 5),
                                Text(
                                  'İlk mesajı gönder ve topluluğu bir araya getir.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white60,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            )
                          : ListView.builder(
                              reverse: true,
                              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
                              itemCount: _messages.length,
                              itemBuilder: (context, index) {
                                final message =
                                    _messages[_messages.length - 1 - index];
                                final username =
                                    message['username']?.toString() ?? 'BEN';
                                return _ClanMessageBubble(
                                  username: username,
                                  body: message['body']?.toString() ?? '',
                                  own: _asInt(message['user_id']) ==
                                      (AuthService.currentUser?.id ?? -1),
                                );
                              },
                            ),
                    ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 7, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _message,
                    minLines: 1,
                    maxLines: 4,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => _send(),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    decoration: InputDecoration(
                      hintText: 'Klanına mesaj yaz…',
                      filled: true,
                      fillColor: BenTokens.panel,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  onPressed: _sending ? null : _send,
                  style: IconButton.styleFrom(
                    backgroundColor: BenTokens.cyan,
                    foregroundColor: BenTokens.ink,
                  ),
                  icon: _sending
                      ? const SizedBox(
                          width: 17,
                          height: 17,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: BenTokens.ink,
                          ),
                        )
                      : const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ClanMessageBubble extends StatelessWidget {
  const _ClanMessageBubble({
    required this.username,
    required this.body,
    required this.own,
  });

  final String username;
  final String body;
  final bool own;

  @override
  Widget build(BuildContext context) => Align(
        alignment: own ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .78,
          ),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
          decoration: BoxDecoration(
            color: own ? BenTokens.cyan.withValues(alpha: .13) : BenTokens.panel,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: own
                  ? BenTokens.cyan.withValues(alpha: .24)
                  : BenTokens.line,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                own ? 'Sen' : '@$username',
                style: const TextStyle(
                  color: BenTokens.cyan,
                  fontSize: 9,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                body,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      );
}

class _ClanMembersPanel extends StatelessWidget {
  const _ClanMembersPanel({
    required this.members,
    required this.manager,
    required this.owner,
    required this.currentUserId,
    required this.onRemove,
    required this.onSetRole,
  });

  final List<Map<String, dynamic>> members;
  final bool manager;
  final bool owner;
  final int currentUserId;
  final Future<void> Function(int userId)? onRemove;
  final Future<void> Function(int userId, String role)? onSetRole;

  @override
  Widget build(BuildContext context) {
    if (members.isEmpty) {
      return const Center(
        child: Text('Henüz üye listesi yok.', style: TextStyle(color: Colors.white60)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 20),
      itemCount: members.length,
      separatorBuilder: (_, __) => const Divider(
        height: 1,
        color: BenTokens.line,
      ),
      itemBuilder: (context, index) {
        final member = members[index];
        final userId = _asInt(member['user_id']);
        final role = member['role']?.toString() ?? 'member';
        final username = member['username']?.toString() ?? 'BEN';
        final protected = role == 'owner' || role == 'admin';
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          leading: CircleAvatar(
            backgroundColor: BenTokens.cyan.withValues(alpha: .12),
            child: Text(
              username.isNotEmpty ? username.substring(0, 1).toUpperCase() : 'B',
              style: const TextStyle(color: BenTokens.cyan, fontWeight: FontWeight.w900),
            ),
          ),
          title: Text(
            '@$username',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12),
          ),
          subtitle: Text(
            switch (role) {
              'owner' => 'Klan kurucusu',
              'admin' => 'Yönetici',
              _ => 'Üye',
            },
            style: const TextStyle(color: Colors.white54, fontSize: 10),
          ),
          trailing: owner && !protected && userId != currentUserId
              ? PopupMenuButton<String>(
                  tooltip: 'Üye yönetimi',
                  onSelected: (action) async {
                    if (action == 'admin' || action == 'member') {
                      await onSetRole?.call(userId, action);
                    } else if (action == 'remove') {
                      await onRemove?.call(userId);
                    }
                  },
                  itemBuilder: (_) => [
                    if (role == 'member')
                      const PopupMenuItem(
                        value: 'admin',
                        child: Text('Yönetici yap'),
                      ),
                    if (role == 'admin')
                      const PopupMenuItem(
                        value: 'member',
                        child: Text('Yönetici rolünü kaldır'),
                      ),
                    const PopupMenuItem(
                      value: 'remove',
                      child: Text('Klandan çıkar'),
                    ),
                  ],
                  icon: const Icon(Icons.more_vert_rounded, color: Colors.white60),
                )
              : manager && !protected && userId != currentUserId
                  ? IconButton(
                      tooltip: 'Üyeyi çıkar',
                      onPressed: () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (dialogContext) => AlertDialog(
                            backgroundColor: BenTokens.panel,
                            title: const Text('Üyeyi klandan çıkar?'),
                            content: Text('@$username klan sohbetine erişemeyecek.'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dialogContext, false),
                                child: const Text('Vazgeç'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(dialogContext, true),
                                child: const Text('Çıkar'),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true) await onRemove?.call(userId);
                      },
                      icon: const Icon(Icons.person_remove_alt_1_rounded, size: 18, color: Colors.white54),
                    )
                  : role == 'owner'
                      ? const Icon(Icons.workspace_premium_rounded, color: BenTokens.gold, size: 18)
                      : null,
        );
      },
    );
  }
}

class _ClanRequestsPanel extends StatefulWidget {
  const _ClanRequestsPanel({
    required this.repository,
    required this.clanId,
  });

  final SocialRepositoryContract repository;
  final int clanId;

  @override
  State<_ClanRequestsPanel> createState() => _ClanRequestsPanelState();
}

class _ClanRequestsPanelState extends State<_ClanRequestsPanel> {
  List<Map<String, dynamic>> _requests = const [];
  bool _loading = true;
  String? _error;
  final Set<int> _working = {};

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  Future<void> _loadRequests() async {
    setState(() => _loading = true);
    try {
      final rows = await widget.repository.listClanRequests(widget.clanId);
      if (!mounted) return;
      setState(() {
        _requests = rows;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _friendlyError(error);
      });
    }
  }

  Future<void> _review(int userId, String decision) async {
    if (_working.contains(userId)) return;
    setState(() => _working.add(userId));
    try {
      await widget.repository.reviewClanRequest(
        clanId: widget.clanId,
        userId: userId,
        decision: decision,
      );
      await _loadRequests();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_friendlyError(error))),
        );
      }
    } finally {
      if (mounted) setState(() => _working.remove(userId));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: BenTokens.cyan));
    }
    if (_error != null) {
      return _ClanLoadError(message: _error!, onRetry: _loadRequests);
    }
    if (_requests.isEmpty) {
      return const Center(
        child: Text(
          'Bekleyen katılım isteği yok.',
          style: TextStyle(color: Colors.white60, fontSize: 12),
        ),
      );
    }
    return RefreshIndicator(
      color: BenTokens.cyan,
      onRefresh: _loadRequests,
      child: ListView.separated(
        padding: const EdgeInsets.all(14),
        itemCount: _requests.length,
        separatorBuilder: (_, __) => const Divider(color: BenTokens.line),
        itemBuilder: (context, index) {
          final request = _requests[index];
          final userId = _asInt(request['user_id']);
          final username = request['username']?.toString() ?? 'BEN';
          final busy = _working.contains(userId);
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(
              backgroundColor: BenTokens.panel2,
              child: Icon(Icons.person_outline_rounded, color: BenTokens.cyan),
            ),
            title: Text('@$username', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
            subtitle: const Text('Klana katılmak istiyor', style: TextStyle(color: Colors.white54, fontSize: 10)),
            trailing: Wrap(
              spacing: 4,
              children: [
                IconButton(
                  tooltip: 'Reddet',
                  onPressed: busy ? null : () => _review(userId, 'reject'),
                  icon: const Icon(Icons.close_rounded, color: Colors.white54),
                ),
                IconButton.filled(
                  tooltip: 'Onayla',
                  onPressed: busy ? null : () => _review(userId, 'approve'),
                  style: IconButton.styleFrom(
                    backgroundColor: BenTokens.cyan,
                    foregroundColor: BenTokens.ink,
                  ),
                  icon: busy
                      ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.check_rounded),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _CreateClanSheet extends StatefulWidget {
  const _CreateClanSheet();

  @override
  State<_CreateClanSheet> createState() => _CreateClanSheetState();
}

class _CreateClanSheetState extends State<_CreateClanSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _description = TextEditingController();
  String _category = 'Genel';
  String _joinPolicy = 'open';

  static const _categories = [
    'Genel',
    'Keşif',
    'Fotoğraf',
    'Motosiklet',
    'Seyahat',
    'Yerel Topluluk',
    'Sanat',
    'Doğa',
  ];

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_form.currentState?.validate() ?? false)) return;
    Navigator.pop(context, {
      'name': _name.text.trim(),
      'description': _description.text.trim(),
      'category': _category,
      'join_policy': _joinPolicy,
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: BenTokens.panel,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white24,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Yeni klan oluştur',
                    style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'Ortak ilgi alanınızı BEN topluluğunda bir araya getir.',
                    style: TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                  const SizedBox(height: 17),
                  TextFormField(
                    controller: _name,
                    maxLength: 40,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Klan adı', hintText: 'Örn. İstanbul Kaşifleri'),
                    validator: (value) {
                      final length = value?.trim().runes.length ?? 0;
                      return length < 3 ? 'En az 3 karakter gir.' : null;
                    },
                  ),
                  const SizedBox(height: 9),
                  TextFormField(
                    controller: _description,
                    maxLength: 300,
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Açıklama',
                      hintText: 'Bu klanı bir araya getiren şey ne?',
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: _category,
                    decoration: const InputDecoration(labelText: 'Kategori'),
                    items: _categories
                        .map((category) => DropdownMenuItem(
                              value: category,
                              child: Text(category),
                            ))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => _category = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Katılım biçimi',
                    style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 7),
                  _JoinPolicyOption(
                    selected: _joinPolicy == 'open',
                    title: 'Herkese açık',
                    description: 'Herkes doğrudan katılabilir.',
                    icon: Icons.lock_open_rounded,
                    onTap: () => setState(() => _joinPolicy = 'open'),
                  ),
                  const SizedBox(height: 7),
                  _JoinPolicyOption(
                    selected: _joinPolicy == 'approval',
                    title: 'Yönetici onaylı',
                    description: 'Katılım isteklerini klan yöneticileri onaylar.',
                    icon: Icons.verified_user_outlined,
                    onTap: () => setState(() => _joinPolicy = 'approval'),
                  ),
                  const SizedBox(height: 17),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _submit,
                      icon: const Icon(Icons.shield_moon_rounded),
                      label: const Text('Klanı oluştur'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _JoinPolicyOption extends StatelessWidget {
  const _JoinPolicyOption({
    required this.selected,
    required this.title,
    required this.description,
    required this.icon,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String description;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: selected
            ? BenTokens.cyan.withValues(alpha: .10)
            : BenTokens.night2,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? BenTokens.cyan.withValues(alpha: .45) : BenTokens.line,
              ),
            ),
            child: Row(
              children: [
                Icon(icon, color: selected ? BenTokens.cyan : Colors.white54, size: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
                      const SizedBox(height: 3),
                      Text(description, style: const TextStyle(color: Colors.white60, fontSize: 9.5)),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  color: selected ? BenTokens.cyan : Colors.white38,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      );
}

class _ClanLoadError extends StatelessWidget {
  const _ClanLoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_rounded, color: BenTokens.cyan, size: 34),
              const SizedBox(height: 10),
              const Text(
                'Klan bilgileri yüklenemedi',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 5),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60, fontSize: 10),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tekrar dene'),
              ),
            ],
          ),
        ),
      );
}

int _asInt(Object? value) =>
    value is num ? value.toInt() : int.tryParse('${value ?? ''}') ?? 0;

IconData _categoryIcon(String value) => switch (value.toLowerCase()) {
      'keşif' => Icons.explore_rounded,
      'fotoğraf' => Icons.photo_camera_back_rounded,
      'motosiklet' => Icons.two_wheeler_rounded,
      'seyahat' => Icons.flight_takeoff_rounded,
      'yerel topluluk' => Icons.location_city_rounded,
      'sanat' => Icons.palette_outlined,
      'doğa' => Icons.forest_rounded,
      _ => Icons.groups_rounded,
    };

String _friendlyError(Object error) =>
    error.toString().replaceFirst('ApiException: ', '').replaceFirst('Exception: ', '');
