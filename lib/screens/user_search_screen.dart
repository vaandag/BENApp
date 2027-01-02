import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import '../widgets/ben_state_panel.dart';
import '../widgets/ben_search_field.dart';
import '../widgets/ben_surface.dart';
import '../core/theme/app_tokens.dart';

import '../widgets/ben_secondary_bottom_nav.dart';
import '../features/media/domain/media_repository_contract.dart';
import '../services/auth_service.dart';
import '../models/memory.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import 'memory_fullscreen_viewer.dart';
import '../services/trust_safety_actions.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/world/domain/world_discovery_repository_contract.dart';

class UserSearchScreen extends StatefulWidget {
  final SocialRepositoryContract repository;
  final MemoryRepositoryContract memoryRepository;
  final TrustRepositoryContract trustRepository;
  final MediaRepositoryContract mediaRepository;
  final ConnectRepositoryContract connectRepository;

  const UserSearchScreen({
    super.key,
    required this.repository,
    required this.memoryRepository,
    required this.trustRepository,
    required this.mediaRepository,
    required this.connectRepository,
  });

  @override
  State<UserSearchScreen> createState() => _UserSearchScreenState();
}

class _UserSearchScreenState extends State<UserSearchScreen> {
  late final SocialRepositoryContract _socialRepository;
  final TextEditingController _controller = TextEditingController();
  List<Map<String, dynamic>> _users = [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _socialRepository = widget.repository;
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    if (query.isEmpty) {
      setState(() {
        _users = [];
        _error = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final list = await _socialRepository.searchUsers(query);
      if (!mounted) return;
      setState(() {
        _users = list
            .toList();
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _users = [];
          _error = 'Kullanıcı araması tamamlanamadı. Yeniden dene.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BENPageScaffold(
      appBar: BENAppBar(title: const Text('Kullanıcıları bul')),
      bottomNavigationBar: const BENSecondaryBottomNav(),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            BenSearchField(
              controller: _controller,
              onSubmitted: (_) => _search(),
              hintText: 'Kullanıcı ara',
              suffixIcon: IconButton(
                onPressed: _busy ? null : _search,
                tooltip: 'Ara',
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: _busy
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? BenStatePanel(
                          icon: Icons.wifi_off_rounded,
                          title: 'Arama yapılamadı',
                          message: _error!,
                          actionLabel: 'Tekrar dene',
                          onAction: _search,
                          isError: true,
                          compact: true,
                        )
                      : _users.isEmpty
                          ? BenStatePanel(
                              icon: _controller.text.trim().isEmpty
                                  ? Icons.person_search_rounded
                                  : Icons.search_off_rounded,
                              title: _controller.text.trim().isEmpty
                                  ? 'Kullanıcıları keşfet'
                                  : 'Eşleşen kullanıcı bulunamadı',
                              message: _controller.text.trim().isEmpty
                                  ? 'Bir kullanıcı adı yazarak BEN topluluğunda arama yap.'
                                  : 'Başka bir kullanıcı adı deneyebilirsin.',
                              compact: true,
                            )
                          : ListView.separated(
                              padding: const EdgeInsets.only(bottom: BenTokens.space4),
                              itemCount: _users.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: BenTokens.space2),
                              itemBuilder: (context, index) {
                                final user = _users[index];
                                final username = '${user['username'] ?? ''}';
                                final initial = username.isEmpty
                                    ? '?'
                                    : username.substring(0, 1).toUpperCase();
                                final id = int.tryParse('${user['id']}') ?? 0;
                                return BenSurface(
                                  padding: EdgeInsets.zero,
                                  child: ListTile(
                                    leading: CircleAvatar(child: Text(initial)),
                                  title: Text(
                                    '@$username',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  subtitle: Text('Sv. ${user['xp'] ?? 0} XP'),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: id <= 0
                                      ? null
                                      : () => Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => PublicProfileScreen(
                                                userId: id,
                                                repository: _socialRepository,
                                                trustRepository:
                                                    widget.trustRepository,
                                                memoryRepository:
                                                    widget.memoryRepository,
                                                mediaRepository:
                                                    widget.mediaRepository,
                                                connectRepository:
                                                    widget.connectRepository,
                                              ),
                                            ),
                                          ),
                                  ),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}

class PublicProfileScreen extends StatefulWidget {
  final int userId;
  final SocialRepositoryContract repository;
  final TrustRepositoryContract trustRepository;
  final MemoryRepositoryContract memoryRepository;
  final MediaRepositoryContract mediaRepository;
  final ConnectRepositoryContract connectRepository;
  final WorldDiscoveryRepositoryContract? discoveryRepository;
  final ValueChanged<Memory>? onOpenMemoryMap;

  const PublicProfileScreen({
    super.key,
    required this.userId,
    required this.repository,
    required this.trustRepository,
    required this.memoryRepository,
    required this.mediaRepository,
    required this.connectRepository,
    this.discoveryRepository,
    this.onOpenMemoryMap,
  });

  @override
  State<PublicProfileScreen> createState() => _PublicProfileScreenState();
}

class _PublicProfileScreenState extends State<PublicProfileScreen> {
  late final SocialRepositoryContract _socialRepository;
  late final TrustRepositoryContract _trustRepository;
  late final MemoryRepositoryContract _memoryRepository;
  Map<String, dynamic>? _user;
  List<Memory> _memories = [];
  bool _busy = true;
  bool _loadingMemories = true;
  bool _following = false;

  @override
  void initState() {
    super.initState();
    _socialRepository = widget.repository;
    _trustRepository = widget.trustRepository;
    _memoryRepository = widget.memoryRepository;
    _load();
  }

  Future<void> _load() async {
    try {
      final viewer = AuthService.currentUser?.id ?? 0;
      final data = await _socialRepository.getUser(
        widget.userId,
        viewerId: viewer,
      );
      List<Memory> memories = [];
      try {
        memories = await _memoryRepository.list(
          userId: widget.userId,
          scope: 'discover',
          limit: 100,
        );
      } catch (_) {
        // Keep the public profile usable even when the memory feed is offline.
      }
      if (!mounted) return;
      setState(() {
        _user = Map<String, dynamic>.from(data);
        _following = data['following_me'] == true;
        _memories = memories.where((memory) => !memory.isExpired).toList();
        _busy = false;
        _loadingMemories = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _loadingMemories = false;
        });
      }
    }
  }

  Future<void> _follow() async {
    final viewer = AuthService.currentUser?.id ?? 0;
    if (viewer <= 0 || viewer == widget.userId) return;
    try {
      final data = await _socialRepository.followUser(
        followerId: viewer,
        followingId: widget.userId,
      );
      if (!mounted) return;
      setState(() => _following = data['active'] == true);
      await _load();
      await widget.discoveryRepository?.trackEvent(
        eventName: 'profile_follow',
        properties: {'surface': 'public_profile'},
      );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_busy) {
      return const BENPageScaffold(
        bottomNavigationBar: BENSecondaryBottomNav(),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final user = _user ?? <String, dynamic>{};
    final name = '${user['username'] ?? 'BEN'}';
    final initial = name.isEmpty ? 'B' : name.substring(0, 1).toUpperCase();
    final avatarUrl = user['avatar_url']?.toString().trim() ?? '';
    final bio = user['bio']?.toString().trim() ?? '';
    final stories = _memories.where((memory) => memory.isStory).toList();
    final posts = _memories.where((memory) => !memory.isStory).toList();
    // The public map footprint is strictly limited to public, located
    // memories. Follower-only and private coordinates never enter this view.
    final publicLocationMemories = _memories
        .where((item) => item.privacy == 'public' && item.hasLocation)
        .toList(growable: false);
    final locationGroups = <String, List<Memory>>{};
    for (final memory in publicLocationMemories) {
      final latCell = (memory.latitude! * 100).round();
      final lngCell = (memory.longitude! * 100).round();
      final key = latCell.toString() + ':' + lngCell.toString();
      locationGroups.putIfAbsent(key, () => <Memory>[]).add(memory);
    }
    final locationEntries = locationGroups.values.toList(growable: false);
    final isOwnProfile = AuthService.currentUser?.id == widget.userId;
    final xp = int.tryParse('${user['xp'] ?? 0}') ?? 0;

    return BENPageScaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: BENAppBar(
        title: Text('@$name'),
        actions: [
          if (!isOwnProfile)
            PopupMenuButton<String>(
              tooltip: 'Profil seçenekleri',
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (value) {
                if (value == 'report') {
                  TrustSafetyActions.report(
                    context,
                    targetType: 'user',
                    targetId: widget.userId,
                    repository: _trustRepository,
                  );
                } else if (value == 'block') {
                  TrustSafetyActions.block(
                    context,
                    userId: widget.userId,
                    username: name,
                    repository: _trustRepository,
                  );
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'report',
                  child: Row(
                    children: [
                      Icon(Icons.flag_outlined, size: 18),
                      SizedBox(width: 9),
                      Text('Şikâyet et'),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'block',
                  child: Row(
                    children: [
                      Icon(Icons.block_rounded, size: 18),
                      SizedBox(width: 9),
                      Text('Engelle'),
                    ],
                  ),
                ),
              ],
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 34),
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  BenTokens.panel,
                  BenTokens.navy,
                  BenTokens.ink,
                ],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(
                color: BenTokens.cyan.withValues(alpha: .34),
              ),
              boxShadow: [
                BoxShadow(
                  color: BenTokens.cyan.withValues(alpha: .09),
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                ),
                ...BenTokens.softShadow(true),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(27),
              child: Stack(
                children: [
                  Positioned(
                    top: -72,
                    right: -46,
                    child: Container(
                      width: 190,
                      height: 190,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: BenTokens.cyan.withValues(alpha: .07),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: -92,
                    left: -62,
                    child: Container(
                      width: 190,
                      height: 190,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: BenTokens.violet.withValues(alpha: .055),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 19, 18, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 94,
                              height: 94,
                              padding: const EdgeInsets.all(3),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    BenTokens.cyanBright,
                                    BenTokens.cyan,
                                    BenTokens.violet,
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: BenTokens.cyan.withValues(alpha: .28),
                                    blurRadius: 20,
                                    spreadRadius: 1,
                                  ),
                                ],
                              ),
                              child: ClipOval(
                                child: avatarUrl.isNotEmpty
                                    ? Image.network(
                                        avatarUrl,
                                        width: 88,
                                        height: 88,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, __, ___) =>
                                            _PublicAvatarFallback(initial: initial),
                                      )
                                    : _PublicAvatarFallback(initial: initial),
                              ),
                            ),
                            const SizedBox(width: 15),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: BenTokens.cyan.withValues(alpha: .12),
                                      borderRadius: BorderRadius.circular(99),
                                      border: Border.all(
                                        color: BenTokens.cyan.withValues(alpha: .25),
                                      ),
                                    ),
                                    child: const Text(
                                      'BEN DÜNYASI',
                                      style: TextStyle(
                                        color: BenTokens.cyanBright,
                                        fontSize: 8,
                                        letterSpacing: .9,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    '@$name',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: BenTokens.white,
                                      fontSize: 21,
                                      height: 1.05,
                                      fontWeight: FontWeight.w900,
                                      letterSpacing: -.55,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: BenTokens.gold.withValues(alpha: .10),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: BenTokens.gold.withValues(alpha: .25),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.bolt_rounded,
                                          color: BenTokens.goldBright,
                                          size: 13,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          '$xp XP',
                                          style: const TextStyle(
                                            color: BenTokens.goldBright,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Text(
                          bio.isNotEmpty ? bio : 'Henüz bir biyografi eklenmemiş.',
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: bio.isNotEmpty
                                ? BenTokens.white.withValues(alpha: .88)
                                : BenTokens.muted,
                            fontSize: 12.5,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 17),
                        Row(
                          children: [
                            _Stat(
                              '${user['followers'] ?? 0}',
                              'TAKİPÇİ',
                            ),
                            const SizedBox(width: 8),
                            _Stat(
                              '${user['following'] ?? 0}',
                              'TAKİP',
                            ),
                            const SizedBox(width: 8),
                            _Stat(
                              '${_memories.length}',
                              'PAYLAŞIM',
                            ),
                          ],
                        ),
                        const SizedBox(height: 15),
                        SizedBox(
                          width: double.infinity,
                          height: 47,
                          child: FilledButton.icon(
                            onPressed: isOwnProfile ? null : _follow,
                            icon: Icon(
                              _following
                                  ? Icons.check_circle_rounded
                                  : Icons.person_add_alt_1_rounded,
                              size: 18,
                            ),
                            label: Text(
                              isOwnProfile
                                  ? 'Kendi profilin'
                                  : _following
                                      ? 'Takip ediliyor'
                                      : 'Takip et',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: _following
                                  ? BenTokens.panel2
                                  : BenTokens.cyan,
                              foregroundColor: _following
                                  ? BenTokens.cyanBright
                                  : BenTokens.ink,
                              disabledBackgroundColor:
                                  BenTokens.panel2.withValues(alpha: .7),
                              disabledForegroundColor: BenTokens.muted,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(15),
                                side: BorderSide(
                                  color: BenTokens.cyan.withValues(
                                    alpha: _following ? .32 : .0,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 25),
          _PublicSectionHeading(
            title: 'STORY',
            subtitle: '24 saatlik paylaşımlar',
            count: stories.length,
            icon: Icons.bolt_rounded,
          ),
          const SizedBox(height: 12),
          if (_loadingMemories)
            const _ProfileEmptyTile(
              text: 'Paylaşımlar yükleniyor…',
              loading: true,
            )
          else if (stories.isEmpty)
            const _ProfileEmptyTile(
              text: 'Henüz görüntülenebilir bir Story yok.',
            )
          else
            SizedBox(
              height: 205,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: 2),
                itemCount: stories.length > 20 ? 20 : stories.length,
                separatorBuilder: (_, __) => const SizedBox(width: 11),
                itemBuilder: (context, index) {
                  final memory = stories[index];
                  return SizedBox(
                    width: 148,
                    child: _PublicMemoryTile(
                      memory: memory,
                      mediaRepository: widget.mediaRepository,
                      isStory: true,
                      onTap: () => _openPublicMemory(memory),
                    ),
                  );
                },
              ),
            ),
          if (locationEntries.isNotEmpty) ...[
            const SizedBox(height: 26),
            _PublicSectionHeading(
              title: 'HARİTA İZİ',
              subtitle: locationEntries.length.toString() + ' farklı konumda ' + locationEntries.fold<int>(0, (sum, group) => sum + group.length).toString() + ' herkese açık anı · Dokun, 3D haritada aç',
              count: locationEntries.length,
              icon: Icons.public_rounded,
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 112,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: 2),
                itemCount: locationEntries.length > 12 ? 12 : locationEntries.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final group = locationEntries[index];
                  final sample = group.first;
                  final title = sample.title?.trim().isNotEmpty == true
                      ? sample.title!.trim()
                      : (sample.description?.trim().isNotEmpty == true
                          ? sample.description!.trim()
                          : 'Konum anısı');
                  return SizedBox(
                    width: 196,
                    child: Material(
                      color: BenTokens.panel,
                      borderRadius: BorderRadius.circular(18),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _openMemoryOnWorldMap(sample),
                        child: Padding(
                          padding: const EdgeInsets.all(13),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                const Icon(Icons.location_on_rounded, color: BenTokens.cyan, size: 18),
                                const SizedBox(width: 6),
                                Text('Konum izi ' + (index + 1).toString(), style: const TextStyle(color: BenTokens.cyan, fontSize: 10, fontWeight: FontWeight.w900)),
                                const Spacer(),
                                Text(group.length.toString() + ' anı', style: const TextStyle(color: BenTokens.muted, fontSize: 9)),
                              ]),
                              const Spacer(),
                              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                              const SizedBox(height: 3),
                              Row(children: [
                                const Icon(Icons.view_in_ar_rounded, color: BenTokens.cyan, size: 13),
                                const SizedBox(width: 4),
                                Text('3D haritada gör', style: TextStyle(color: BenTokens.white.withValues(alpha: .68), fontSize: 9, fontWeight: FontWeight.w700)),
                              ]),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 26),
          _PublicSectionHeading(
            title: 'ANILAR',
            subtitle: 'Haritada bıraktığı izler',
            count: posts.length,
            icon: Icons.auto_awesome_rounded,
          ),
          const SizedBox(height: 12),
          if (_loadingMemories)
            const _ProfileEmptyTile(
              text: 'Anılar yükleniyor…',
              loading: true,
            )
          else if (posts.isEmpty)
            const _ProfileEmptyTile(
              text: 'Bu kullanıcı henüz kalıcı anı paylaşmadı.',
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: posts.length > 60 ? 60 : posts.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 11,
                mainAxisSpacing: 12,
                childAspectRatio: .79,
              ),
              itemBuilder: (context, index) {
                final memory = posts[index];
                return _PublicMemoryTile(
                  memory: memory,
                  mediaRepository: widget.mediaRepository,
                  onTap: () => _openPublicMemory(memory),
                );
              },
            ),
        ],
      ),
    );
  }

  void _openMemoryOnWorldMap(Memory memory) {
    final openMap = widget.onOpenMemoryMap;
    if (openMap != null) {
      Navigator.of(context).pop();
      openMap(memory);
      return;
    }
    _openPublicMemory(memory);
  }

  void _openPublicMemory(Memory memory) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MemoryFullscreenViewer(
          memory: memory,
          memories: _memories,
          socialRepository: _socialRepository,
          mediaRepository: widget.mediaRepository,
          memoryRepository: _memoryRepository,
          connectRepository: widget.connectRepository,
          trustRepository: _trustRepository,
        ),
      ),
    );
  }

}

class _PublicMemoryTile extends StatelessWidget {
  final Memory memory;
  final MediaRepositoryContract mediaRepository;
  final VoidCallback onTap;
  final bool isStory;

  const _PublicMemoryTile({
    required this.memory,
    required this.mediaRepository,
    required this.onTap,
    this.isStory = false,
  });

  IconData get _icon => switch (memory.type) {
        MemoryType.photo => Icons.photo_rounded,
        MemoryType.video => Icons.play_circle_fill_rounded,
        MemoryType.music => Icons.music_note_rounded,
        MemoryType.location => Icons.location_on_rounded,
        MemoryType.text => Icons.notes_rounded,
      };

  Widget _preview(BuildContext context) {
    if (memory.photo != null) {
      return Image.file(
        memory.photo!,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _fallback(),
      );
    }

    final url = memory.mediaUrl?.trim() ?? '';
    if (memory.type == MemoryType.photo && url.isNotEmpty) {
      final request = mediaRepository.resolveProtectedMedia(url);
      return Image.network(
        request.uri.toString(),
        headers: request.headers,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => _fallback(),
      );
    }
    return _fallback();
  }

  Widget _fallback() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            BenTokens.panel2,
            BenTokens.navy,
            BenTokens.ink,
          ],
        ),
      ),
      child: Center(
        child: Icon(
          _icon,
          size: 42,
          color: BenTokens.cyan.withValues(alpha: .82),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = memory.title?.trim().isNotEmpty == true
        ? memory.title!.trim()
        : memory.type.name.toUpperCase();
    final body = memory.text?.trim().isNotEmpty == true
        ? memory.text!.trim()
        : memory.description?.trim() ?? '';
    final subtitle = body.isNotEmpty
        ? body
        : memory.hasLocation
            ? 'Konumlu paylaşım'
            : 'BEN dünyasından bir iz';
    final date =
        '${memory.createdAt.day.toString().padLeft(2, '0')}.${memory.createdAt.month.toString().padLeft(2, '0')}.${memory.createdAt.year}';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(19),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                BenTokens.panel2,
                BenTokens.panel,
                BenTokens.ink,
              ],
            ),
            borderRadius: BorderRadius.circular(19),
            border: Border.all(
              color: BenTokens.cyan.withValues(alpha: .22),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .18),
                blurRadius: 13,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _preview(context),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x22000000),
                            Color(0x00000000),
                            Color(0x99000000),
                          ],
                          stops: [0, .38, 1],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 8,
                      left: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: (isStory ? BenTokens.cyan : BenTokens.gold)
                              .withValues(alpha: .90),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          isStory ? 'STORY' : 'ANI',
                          style: const TextStyle(
                            color: BenTokens.ink,
                            fontSize: 8,
                            letterSpacing: .55,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        width: 25,
                        height: 25,
                        decoration: BoxDecoration(
                          color: BenTokens.ink.withValues(alpha: .72),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: BenTokens.cyan.withValues(alpha: .35),
                          ),
                        ),
                        child: const Icon(
                          Icons.arrow_outward_rounded,
                          color: BenTokens.cyanBright,
                          size: 13,
                        ),
                      ),
                    ),
                    Positioned(
                      left: 8,
                      bottom: 9,
                      child: Text(
                        date,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 8,
                          fontWeight: FontWeight.w800,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 5),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: BenTokens.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        if (memory.hasLocation) ...[
                          const Icon(
                            Icons.location_on_rounded,
                            color: BenTokens.cyan,
                            size: 11,
                          ),
                          const SizedBox(width: 3),
                        ],
                        Expanded(
                          child: Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: BenTokens.white.withValues(alpha: .62),
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PublicSectionHeading extends StatelessWidget {
  final String title;
  final String subtitle;
  final int count;
  final IconData icon;

  const _PublicSectionHeading({
    required this.title,
    required this.subtitle,
    required this.count,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: BenTokens.cyan.withValues(alpha: .12),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: BenTokens.cyan.withValues(alpha: .24),
            ),
          ),
          child: Icon(icon, color: BenTokens.cyanBright, size: 19),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: BenTokens.white,
                  fontSize: 13,
                  letterSpacing: .55,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  color: BenTokens.muted,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Container(
          constraints: const BoxConstraints(minWidth: 32),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: BenTokens.panel2,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: BenTokens.cyan.withValues(alpha: .18),
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            '$count',
            style: const TextStyle(
              color: BenTokens.cyanBright,
              fontSize: 10,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
  }
}

class _PublicAvatarFallback extends StatelessWidget {
  final String initial;

  const _PublicAvatarFallback({required this.initial});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: BenTokens.panel2,
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          color: BenTokens.cyanBright,
          fontSize: 34,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _ProfileEmptyTile extends StatelessWidget {
  final String text;
  final bool loading;

  const _ProfileEmptyTile({
    required this.text,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 22),
      decoration: BoxDecoration(
        color: BenTokens.panel.withValues(alpha: .78),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: BenTokens.cyan.withValues(alpha: .16),
        ),
      ),
      child: Column(
        children: [
          if (loading)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: BenTokens.cyan,
              ),
            )
          else
            const Icon(
              Icons.auto_stories_outlined,
              color: BenTokens.cyan,
              size: 27,
            ),
          const SizedBox(height: 9),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: BenTokens.muted,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;

  const _Stat(this.value, this.label);

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .045),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: Colors.white.withValues(alpha: .085),
          ),
        ),
        child: Column(
          children: [
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: BenTokens.white,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: const TextStyle(
                color: BenTokens.muted,
                fontSize: 8,
                letterSpacing: .55,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
