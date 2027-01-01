import 'dart:async';

import '../widgets/ben_secondary_bottom_nav.dart';
import '../widgets/ben_sliding_top_bar.dart';
import 'package:flutter/material.dart';
import '../widgets/ben_page_scaffold.dart';

import '../features/media/domain/media_repository_contract.dart';
import '../core/theme/app_tokens.dart';
import '../widgets/ben_social_icons.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../features/intelligence/domain/discovery_search_service.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/world/domain/world_discovery_repository_contract.dart';
import '../models/memory.dart';
import '../services/auth_service.dart';
import 'memory_fullscreen_viewer.dart';
import 'user_search_screen.dart';

class GlobalSearchScreen extends StatefulWidget {
  final SocialRepositoryContract socialRepository;
  final TrustRepositoryContract trustRepository;
  final MemoryRepositoryContract memoryRepository;
  final DiscoverySearchService discoverySearch;
  final MediaRepositoryContract mediaRepository;
  final ConnectRepositoryContract connectRepository;
  final WorldDiscoveryRepositoryContract? discoveryRepository;
  final int unreadNotificationCount;
  final ValueChanged<int>? onSelectFeedTab;
  final VoidCallback? onOpenNotifications;
  final ValueChanged<Memory>? onOpenMemoryMap;

  const GlobalSearchScreen({
    super.key,
    required this.socialRepository,
    required this.trustRepository,
    required this.memoryRepository,
    required this.discoverySearch,
    required this.mediaRepository,
    required this.connectRepository,
    this.discoveryRepository,
    this.unreadNotificationCount = 0,
    this.onSelectFeedTab,
    this.onOpenNotifications,
    this.onOpenMemoryMap,
  });

  @override
  State<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends State<GlobalSearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode(debugLabel: 'ben-global-search');
  late final DiscoverySearchService _searchService;
  late final MemoryRepositoryContract _memoryRepository;

  Timer? _debounce;
  int _generation = 0;
  int _tab = 0;
  bool _loading = false;
  bool _partialFailure = false;
  String _query = '';
  List<Map<String, dynamic>> _users = [];
  List<Memory> _posts = [];

  @override
  void initState() {
    super.initState();
    _memoryRepository = widget.memoryRepository;
    _searchService = widget.discoverySearch;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _generation++;
    _controller.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _onHeaderSelected(BenSlidingTopBarItem item) {
    if (item == BenSlidingTopBarItem.search) {
      _searchFocusNode.requestFocus();
      return;
    }

    if (item == BenSlidingTopBarItem.notifications) {
      final callback = widget.onOpenNotifications;
      if (callback == null) return;
      Navigator.of(context).pop();
      callback();
      return;
    }

    final callback = widget.onSelectFeedTab;
    if (callback == null) return;
    final index = switch (item) {
      BenSlidingTopBarItem.discover => 0,
      BenSlidingTopBarItem.following => 1,
      _ => 0,
    };
    Navigator.of(context).pop();
    callback(index);
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    final generation = ++_generation;
    setState(() {
      _query = query;
      _users = [];
      _posts = [];
      _partialFailure = false;
      _loading = query.length >= 2;
    });
    if (query.length < 2) return;
    _debounce = Timer(const Duration(milliseconds: 320), () {
      unawaited(_search(query, generation));
    });
  }

  Future<void> _search(String query, int generation) async {
    try {
      final results = await _searchService.search(
        query,
        excludeUserId: AuthService.currentUser?.id,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _users = results.users;
        _posts = results.memories;
        _partialFailure = results.hasFailures;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _users = [];
        _posts = [];
        _partialFailure = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final resultCount = _tab == 0 ? _users.length : _posts.length;
    return BENPageScaffold(
      backgroundColor: dark ? BenTokens.night : BenTokens.paper,
      bottomNavigationBar: const BENSecondaryBottomNav(),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            BenSlidingTopBar(
              selectedItem: BenSlidingTopBarItem.search,
              unreadNotificationCount: widget.unreadNotificationCount,
              onBack: () => Navigator.of(context).maybePop(),
              onSelected: _onHeaderSelected,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: TextField(
                controller: _controller,
                autofocus: true,
                focusNode: _searchFocusNode,
                onChanged: _onQueryChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Padding(padding:EdgeInsets.all(12),child:BENSearchIcon(size:20,color:BenTokens.muted,accentColor:BenTokens.cyan)),
                  hintText: 'Kişi, anı veya #etiket ara',
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _controller.clear();
                            _onQueryChanged('');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  _SearchTab(label: 'Kişiler', count: _users.length, selected: _tab == 0, onTap: () => setState(() => _tab = 0)),
                  const SizedBox(width: 8),
                  _SearchTab(label: 'Anılar', count: _posts.length, selected: _tab == 1, onTap: () => setState(() => _tab = 1)),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (_partialFailure)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _users.isEmpty && _posts.isEmpty
                        ? 'Arama hizmetine şu anda ulaşılamıyor.'
                        : 'Bazı arama kaynakları yanıt vermedi; mevcut sonuçlar gösteriliyor.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator(color: BenTokens.cyan))
                  : _query.length < 2
                      ? const _SearchHint()
                      : resultCount == 0
                          ? const _SearchEmpty()
                          : _tab == 0 ? _userResults() : _postResults(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _userResults() => ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
        itemCount: _users.length,
        separatorBuilder: (_, _) => const Divider(height: 1, indent: 68),
        itemBuilder: (context, index) {
          final row = _users[index];
          final id = int.tryParse('${row['id']}') ?? 0;
          final name = '${row['username'] ?? 'BEN kullanıcısı'}';
          final avatar = '${row['avatar_url'] ?? ''}';
          return ListTile(
            leading: CircleAvatar(
              backgroundColor: BenTokens.cyan.withValues(alpha: .16),
              backgroundImage: avatar.startsWith('http') ? NetworkImage(avatar) : null,
              child: avatar.startsWith('http') ? null : Text(name.isEmpty ? 'B' : name.substring(0, 1).toUpperCase()),
            ),
            title: Text('@$name', style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: Text('Sv. ${row['xp'] ?? 0} XP'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: id <= 0 ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => PublicProfileScreen(
              userId: id,
              repository: widget.socialRepository,
              trustRepository: widget.trustRepository,
              memoryRepository: _memoryRepository,
              mediaRepository: widget.mediaRepository,
              connectRepository: widget.connectRepository,
              discoveryRepository: widget.discoveryRepository,
              onOpenMemoryMap: widget.onOpenMemoryMap == null
                  ? null
                  : (memory) {
                      Navigator.of(context).pop();
                      widget.onOpenMemoryMap!(memory);
                    },
            ))),
          );
        },
      );

  Widget _postResults() => ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
        itemCount: _posts.length,
        separatorBuilder: (_, _) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final memory = _posts[index];
          final title = memory.title?.trim().isNotEmpty == true
              ? memory.title!
              : memory.text?.trim().isNotEmpty == true ? memory.text! : 'Konum anısı';
          final tags = memory.tags.map((tag) => '#$tag').join('  ');
          return ListTile(
            leading: _MemorySearchThumb(memory: memory, mediaRepository: widget.mediaRepository),
            title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
            subtitle: Text([
              if (memory.ownerUsername?.isNotEmpty == true) '@${memory.ownerUsername}',
              if (tags.isNotEmpty) tags,
            ].join('  •  '), maxLines: 2, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 15),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => MemoryFullscreenViewer(
              memory: memory,
              memories: _posts,
              socialRepository: widget.socialRepository,
              mediaRepository: widget.mediaRepository,
              memoryRepository: _memoryRepository,
              connectRepository: widget.connectRepository,
              trustRepository: widget.trustRepository,
            ))),
          );
        },
      );
}

class _MemorySearchThumb extends StatelessWidget {
  const _MemorySearchThumb({required this.memory, required this.mediaRepository});
  final Memory memory;
  final MediaRepositoryContract mediaRepository;

  @override
  Widget build(BuildContext context) {
    final url = memory.mediaUrl;
    if (url == null || url.isEmpty || memory.type != MemoryType.photo) {
      return Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(color: BenTokens.cyan.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
        child: const Icon(Icons.auto_awesome_rounded, color: BenTokens.cyan),
      );
    }
    final request = mediaRepository.resolveProtectedMedia(url);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        request.uri.toString(),
        headers: request.headers,
        width: 52,
        height: 52,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const Icon(Icons.image_not_supported_rounded),
      ),
    );
  }
}

class _SearchTab extends StatelessWidget {
  const _SearchTab({required this.label, required this.count, required this.selected, required this.onTap});
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
            decoration: BoxDecoration(
              color: selected ? BenTokens.cyan.withValues(alpha: .14) : Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selected ? BenTokens.cyan : Theme.of(context).dividerColor.withValues(alpha: .25)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(label, style: TextStyle(fontWeight: FontWeight.w900, color: selected ? BenTokens.cyan : null)),
                const SizedBox(width: 6),
                Text('$count', style: TextStyle(fontSize: 11, color: selected ? BenTokens.cyan : Theme.of(context).hintColor)),
              ],
            ),
          ),
        ),
      );
}

class _SearchHint extends StatelessWidget {
  const _SearchHint();
  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(padding: EdgeInsets.all(32), child: Text('Kullanıcıları, anıları ve etiketleri bulmak için en az 2 karakter yaz.')),
      );
}

class _SearchEmpty extends StatelessWidget {
  const _SearchEmpty();
  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(padding: EdgeInsets.all(32), child: Text('Bu aramayla eşleşen bir sonuç bulunamadı.')),
      );
}
