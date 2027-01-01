import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import '../widgets/ben_state_panel.dart';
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
            TextField(
              controller: _controller,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                hintText: 'Kullanıcı ara',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  onPressed: _search,
                  icon: const Icon(Icons.arrow_forward_rounded),
                ),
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
                          : ListView.builder(
                              itemCount: _users.length,
                              itemBuilder: (context, index) {
                                final user = _users[index];
                                final username = '${user['username'] ?? ''}';
                                final initial = username.isEmpty
                                    ? '?'
                                    : username.substring(0, 1).toUpperCase();
                                final id = int.tryParse('${user['id']}') ?? 0;
                                return ListTile(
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

  const PublicProfileScreen({
    super.key,
    required this.userId,
    required this.repository,
    required this.trustRepository,
    required this.memoryRepository,
    required this.mediaRepository,
    required this.connectRepository,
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

  const _PublicMemoryTile({
    required this.memory,
    required this.mediaRepository,
    required this.onTap,
  });

  IconData get _icon => switch (memory.type) {
        MemoryType.photo => Icons.photo_rounded,
        MemoryType.video => Icons.play_circle_fill_rounded,
        MemoryType.music => Icons.music_note_rounded,
        MemoryType.location => Icons.location_on_rounded,
        MemoryType.text => Icons.notes_rounded,
      };

  Widget _preview(BuildContext context) {
    final url = memory.mediaUrl;
    if (memory.type == MemoryType.photo &&
        url != null &&
        url.contains('/media/')) {
      final request = mediaRepository.resolveProtectedMedia(url);
      return Image.network(
        request.uri.toString(),
        headers: request.headers,
        width: 64,
        height: 64,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _fallback(context),
      );
    }
    return _fallback(context);
  }

  Widget _fallback(BuildContext context) => Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(_icon, size: 26),
      );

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
            ? 'Konumlu anı'
            : 'BEN dünyasından bir iz';
    final date = '${memory.createdAt.day.toString().padLeft(2, '0')}.${memory.createdAt.month.toString().padLeft(2, '0')}.${memory.createdAt.year}';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: _preview(context),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .65),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      date,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileEmptyTile extends StatelessWidget {
  final String text;
  const _ProfileEmptyTile({required this.text});

  @override
  Widget build(BuildContext context) => ListTile(
        leading: const Icon(Icons.auto_stories_outlined),
        title: Text(text),
      );
}

class _Stat extends StatelessWidget {
  final String value;
  final String label;

  const _Stat(this.value, this.label);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
        Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .55),
          ),
        ),
      ],
    );
  }
}
