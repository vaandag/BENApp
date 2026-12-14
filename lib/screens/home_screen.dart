import 'dart:async';
import 'dart:math' as math;
import 'dart:io';
import 'dart:ui' as ui;
import '../services/auth_service.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:video_player/video_player.dart';
import 'dart:convert';
import 'package:share_plus/share_plus.dart';
import '../widgets/ben_text_share_card.dart';
import '../widgets/ben_text_card_frame.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/app_tokens.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../features/memories/domain/text_card_style.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../features/world/domain/world_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../features/media/domain/media_repository_contract.dart';
import '../models/memory.dart';
import 'ben_3d_map_screen.dart';
import 'memory_fullscreen_viewer.dart';
import 'edit_memory_screen.dart';
import '../features/messages/presentation/messages_screen.dart';

/// BEN ana akışı. Gerçek backend anıları kaynak veridir; demo/bot içerik eklenmez.
class HomeScreen extends StatefulWidget {
  final List<Memory> memories;
  final MediaRepositoryContract mediaRepository;
  final MemoryRepositoryContract memoryRepository;
  final SocialRepositoryContract socialRepository;
  final WorldRepositoryContract worldRepository;
  final ConnectRepositoryContract connectRepository;
  final TrustRepositoryContract trustRepository;
  final List<Memory> connectionMemories;
  final Future<bool> Function(Memory memory)? onDelete;
  final VoidCallback? onCreate;
  final VoidCallback? onOpenLive;
  final ValueChanged<Memory>? onOpenMap;
  final Future<void> Function()? onRefresh;
  final Future<bool?> Function(int filter)? onLoadMore;
  final BenUser? currentUser;

  const HomeScreen({
    super.key,
    required this.memories,
    required this.mediaRepository,
    required this.memoryRepository,
    required this.socialRepository,
    required this.worldRepository,
    required this.connectRepository,
    required this.trustRepository,
    this.connectionMemories = const <Memory>[],
    this.onDelete,
    this.onCreate,
    this.onOpenLive,
    this.onOpenMap,
    this.onRefresh,
    this.onLoadMore,
    this.currentUser,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  late final PageController _pageController;
  late final AnimationController _ambient;
  int _activeFilter = 0;
  int _page = 0;
  bool _loadingMore = false;
  bool _canLoadMore = true;
  String? _lastLoadRequestKey;

  final Set<String> _liked = <String>{};
  final Set<String> _saved = <String>{};

  List<_DemoPerson> get _people {
    final user = widget.currentUser;
    if (user == null) return const <_DemoPerson>[];

    // Following scope contains the signed-in user's own stories and stories
    // from followed accounts. Add only the current user's local/discover
    // stories from the general feed.
    final candidates = <Memory>[
      ...widget.connectionMemories,
      ...widget.memories.where((memory) =>
          memory.ownerId == user.id ||
          (memory.ownerId == null &&
              (memory.ownerUsername == null ||
                  memory.ownerUsername == user.username))),
    ];
    final unique = <String, Memory>{};
    for (final memory in candidates) {
      if (memory.isStory && !memory.isExpired) {
        unique.putIfAbsent(memory.id, () => memory);
      }
    }

    final grouped = <String, List<Memory>>{};
    for (final memory in unique.values) {
      final isMine = memory.ownerId == user.id ||
          (memory.ownerId == null &&
              (memory.ownerUsername == null ||
                  memory.ownerUsername == user.username));
      final ownerKey = isMine
          ? 'me'
          : 'user:${memory.ownerId ?? memory.ownerUsername ?? 'unknown'}';
      grouped.putIfAbsent(ownerKey, () => <Memory>[]).add(memory);
    }

    final keys = grouped.keys.toList()
      ..sort((a, b) {
        if (a == 'me') return -1;
        if (b == 'me') return 1;
        final aLatest = grouped[a]!
            .map((memory) => memory.createdAt)
            .reduce((x, y) => x.isAfter(y) ? x : y);
        final bLatest = grouped[b]!
            .map((memory) => memory.createdAt)
            .reduce((x, y) => x.isAfter(y) ? x : y);
        return bLatest.compareTo(aLatest);
      });

    return keys.map((key) {
      final memories = grouped[key]!
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      final latest = memories.last;
      final isMine = key == 'me';
      final stories = memories.map((memory) {
        final title = memory.title?.trim();
        final place = title != null && title.isNotEmpty
            ? title
            : memory.hasLocation
                ? 'Konumlu anı'
                : 'Konum eklenmedi';
        final text = memory.text?.trim();
        final storyText = text != null && text.isNotEmpty
            ? text
            : 'Yeni bir an bıraktım.';
        final icon = switch (memory.type) {
          MemoryType.video => Icons.play_circle_fill_rounded,
          MemoryType.photo => Icons.photo_camera_rounded,
          MemoryType.location => Icons.location_on_rounded,
          MemoryType.music => Icons.music_note_rounded,
          MemoryType.text => Icons.notes_rounded,
        };
        return _DemoStory(storyText, place, icon, memory: memory);
      }).toList();
      final name = isMine
          ? user.username
          : (latest.ownerUsername?.trim().isNotEmpty == true
              ? latest.ownerUsername!.trim()
              : 'BEN kullanıcısı');
      final avatar = latest.ownerAvatarUrl?.trim().isNotEmpty == true
          ? latest.ownerAvatarUrl!.trim()
          : (isMine ? user.avatarUrl : '');
      return _DemoPerson(
        name,
        _storyAge(latest.createdAt),
        Icons.person_rounded,
        stories,
        avatarUrl: avatar,
      );
    }).toList();
  }

  String _storyAge(DateTime createdAt) {
    final age = DateTime.now().difference(createdAt);
    if (age.inMinutes < 1) return 'Şimdi';
    if (age.inMinutes < 60) return '${age.inMinutes} dk';
    if (age.inHours < 24) return '${age.inHours} sa';
    if (age.inDays == 1) return 'Dün';
    return '${age.inDays} gün';
  }
  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: .88);
    _ambient = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
    _loadSocialState();
  }

  Future<void> _loadSocialState() async {
    final prefs = await SharedPreferences.getInstance();
    final accountId = widget.currentUser?.id ?? AuthService.currentUser?.id ?? 0;
    final savedLikes =
        prefs.getStringList('ben_liked_memories_$accountId') ?? const <String>[];
    final savedItems =
        prefs.getStringList('ben_saved_memories_$accountId') ?? const <String>[];
    if (!mounted) return;
    setState(() {
      _liked.addAll(savedLikes);
      _saved.addAll(savedItems);
      _syncServerSocialState();
    });
  }

  Future<void> _persistSocialState() async {
    final prefs = await SharedPreferences.getInstance();
    final accountId = widget.currentUser?.id ?? AuthService.currentUser?.id ?? 0;
    await prefs.setStringList('ben_liked_memories_$accountId', _liked.toList());
    await prefs.setStringList('ben_saved_memories_$accountId', _saved.toList());
  }

  void _syncServerSocialState() {
    for (final memory in [...widget.memories, ...widget.connectionMemories]) {
      if (memory.ownerId == null) continue;
      if (memory.isFavorite) {
        _liked.add(memory.id);
      } else {
        _liked.remove(memory.id);
      }
      if (memory.isPinned) {
        _saved.add(memory.id);
      } else {
        _saved.remove(memory.id);
      }
    }
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncServerSocialState();
    if (oldWidget.memories.length != widget.memories.length ||
        oldWidget.connectionMemories.length != widget.connectionMemories.length) {
      _lastLoadRequestKey = null;
    }
  }

  Future<void> _refreshFeed() async {
    await widget.onRefresh?.call();
    if (!mounted) return;
    setState(() {
      _canLoadMore = true;
      _lastLoadRequestKey = null;
    });
  }

  Future<void> _loadMoreIfNeeded(int index, int count) async {
    if (count == 0 ||
        index < count - 1 ||
        _loadingMore ||
        !_canLoadMore ||
        widget.onLoadMore == null) {
      return;
    }
    final requestKey = '$_activeFilter:$count';
    if (_lastLoadRequestKey == requestKey) return;
    _lastLoadRequestKey = requestKey;
    setState(() => _loadingMore = true);
    try {
      final hasMore = await widget.onLoadMore!(_activeFilter);
      if (!mounted) return;
      setState(() {
        if (hasMore == null) {
          _lastLoadRequestKey = null;
        } else {
          _canLoadMore = hasMore;
        }
      });
    } catch (_) {
      _lastLoadRequestKey = null;
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _ambient.dispose();
    super.dispose();
  }

  List<_FeedMemory> get _feed {
    // Akış = keşfet mantığı. Bağlar = takip ettiğimiz kişilerden gelen akış.
    // Backend scope desteği yoksa MainScreen aynı veri kümesini güvenli şekilde
    // sağlayabilir; UI yine tek ve tutarlı bir akış deneyimi sunar.
    final source = _activeFilter == 1 ? widget.connectionMemories : widget.memories;
    final real = source.map(_FeedMemory.fromReal).toList();
    return real;
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: dark ? BenTokens.night : const Color(0xFFF1F6F3),
      body: Stack(
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _ambient,
              builder: (_, _) => CustomPaint(
                painter: _LiveBackdropPainter(
                  phase: _ambient.value,
                  dark: dark,
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: RefreshIndicator(
              color: BenTokens.gold,
              onRefresh: _refreshFeed,
              child: CustomScrollView(
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                slivers: [
                  SliverToBoxAdapter(child: _stories(context)),
                  SliverToBoxAdapter(child: _filterBar(context)),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 520,
                      child: feed.isEmpty
                          ? _emptyState(context)
                          : PageView.builder(
                              controller: _pageController,
                              physics: const BouncingScrollPhysics(),
                              itemCount: feed.length,
                              onPageChanged: (value) {
                                setState(() => _page = value);
                                unawaited(_loadMoreIfNeeded(value, feed.length));
                              },
                              itemBuilder: (context, index) {
                                final item = feed[index];
                                return AnimatedBuilder(
                                  animation: _pageController,
                                  builder: (context, child) {
                                    double scale = 1;
                                    if (_pageController.hasClients && _pageController.position.haveDimensions) {
                                      final current = _pageController.page ?? _page.toDouble();
                                      scale = (1 - ((current - index).abs() * .07)).clamp(.93, 1.0);
                                    }
                                    return Transform.scale(scale: scale, child: child);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(10, 5, 10, 14),
                                    child: _LiveMemoryCard(
                                      key: ValueKey<String>('live-memory-${item.id}'),
                                      item: item,
                                      isActive: index == _page,
                                      liked: _liked.contains(item.id),
                                      saved: _saved.contains(item.id),
                                      onLike: () => _toggleRemote(item, like: true),
                                      onSave: () => _toggleRemote(item, like: false),
                                      onOpen: () => _openMemory(context, item),
                                      onOpenMap: item.memory?.hasLocation == true ? () => _openMemoryMap(context, item) : null,
                                      onShare: () => _shareMemory(context, item),
                                      mediaRepository: widget.mediaRepository,
                                      socialRepository: widget.socialRepository,
                                      canManage: item.memory != null &&
                                          _canManageFeedMemory(item.memory!),
                                      onEdit: () => _editFeedMemory(context, item),
                                      onDelete: () => _deleteFeedMemory(context, item),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 130)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stories(BuildContext context) {
    final people = _people;
    if (people.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 104,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
        scrollDirection: Axis.horizontal,
        itemCount: people.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final p = people[index];
          return SizedBox(
            width: 76,
            child: InkWell(
              borderRadius: BorderRadius.circular(38),
              splashColor: BenTokens.cyan.withValues(alpha: .18),
              onTap: () => _showStoryViewer(context, index),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [BenTokens.gold, Color(0xFFFFF3A1), BenTokens.gold])),
                    child: Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(color: BenTokens.panel2, shape: BoxShape.circle, border: Border.all(color: Colors.black, width: 2)),
                      child: p.avatarUrl.trim().isNotEmpty
                           ? ClipOval(
                               child: Image.network(
                                 p.avatarUrl,
                                 width: 54,
                                 height: 54,
                                 fit: BoxFit.cover,
                                 errorBuilder: (_, _, _) => Icon(
                                   p.icon,
                                   color: BenTokens.gold,
                                   size: 23,
                                 ),
                               ),
                             )
                           : Icon(p.icon, color: BenTokens.gold, size: 23),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _filterBar(BuildContext context) {
    const items = [
      (
        'Akış',
        'BEN dünyasındaki herkese açık anları keşfet.',
        Icons.explore_rounded,
      ),
      (
        'Bağlar',
        'Takip ettiğin kişilerin paylaşımlarını gör.',
        Icons.hub_rounded,
      ),
    ];
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 7, 18, 9),
      child: Column(
        children: [
          for (var index = 0; index < items.length; index++) ...[
            if (index > 0) const SizedBox(height: 8),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() {
                _activeFilter = index;
                _page = 0;
                _canLoadMore = true;
                _lastLoadRequestKey = null;
                if (_pageController.hasClients) _pageController.jumpToPage(0);
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  gradient: _activeFilter == index
                      ? const LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [BenTokens.cyan, BenTokens.cyanBright],
                        )
                      : null,
                  color: _activeFilter == index
                      ? null
                      : (dark
                          ? Colors.white.withValues(alpha: .045)
                          : Colors.white.withValues(alpha: .72)),
                  borderRadius: BorderRadius.circular(15),
                  border: Border.all(
                    color: _activeFilter == index
                        ? Colors.transparent
                        : Theme.of(context).dividerColor.withValues(alpha: .24),
                  ),
                  boxShadow: _activeFilter == index
                      ? [
                          BoxShadow(
                            color: BenTokens.cyan.withValues(alpha: .14),
                            blurRadius: 14,
                            offset: const Offset(0, 5),
                          ),
                        ]
                      : const [],
                ),
                child: Row(
                  children: [
                    Icon(
                      items[index].$3,
                      size: 19,
                      color: _activeFilter == index
                          ? BenTokens.ink
                          : Theme.of(context).colorScheme.onSurface.withValues(alpha: .72),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            items[index].$1,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: _activeFilter == index
                                  ? BenTokens.ink
                                  : Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            items[index].$2,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: _activeFilter == index
                                  ? BenTokens.ink.withValues(alpha: .72)
                                  : Theme.of(context).colorScheme.onSurface.withValues(alpha: .52),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      _activeFilter == index
                          ? Icons.check_circle_rounded
                          : Icons.chevron_right_rounded,
                      size: 18,
                      color: _activeFilter == index
                          ? BenTokens.ink.withValues(alpha: .8)
                          : Theme.of(context).colorScheme.onSurface.withValues(alpha: .38),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    return Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.auto_awesome_rounded, color: BenTokens.gold, size: 42), const SizedBox(height: 12), const Text('Akış sessiz.', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)), const SizedBox(height: 6), const Text('İlk anını bırak ve BEN dünyasını başlat.', textAlign: TextAlign.center), const SizedBox(height: 18), FilledButton.icon(onPressed: widget.onCreate, icon: const Icon(Icons.auto_awesome_rounded), label: const Text('İlk anını bırak'))])));
  }

  Future<void> _openMemory(BuildContext context, _FeedMemory item) async {
    final memory = item.memory;
    if (memory == null) return;
    final deleted = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => MemoryFullscreenViewer(
          memory: memory,
          memories: widget.memories,
          onDelete: widget.onDelete,
          onRefresh: widget.onRefresh,
          socialRepository: widget.socialRepository,
          mediaRepository: widget.mediaRepository,
          memoryRepository: widget.memoryRepository,
          connectRepository: widget.connectRepository,
          trustRepository: widget.trustRepository,
        ),
      ),
    );
    if (deleted != true) await widget.onRefresh?.call();
  }

  bool _canManageFeedMemory(Memory memory) {
    final accountId = widget.currentUser?.id ?? AuthService.currentUser?.id;
    return memory.ownerId == null ||
        (accountId != null && accountId > 0 && memory.ownerId == accountId);
  }

  Future<void> _editFeedMemory(BuildContext context, _FeedMemory item) async {
    final memory = item.memory;
    if (memory == null || !_canManageFeedMemory(memory)) return;

    final updated = await Navigator.of(context).push<Memory>(
      MaterialPageRoute(
        builder: (_) => EditMemoryScreen(
          memory: memory,
          memoryRepository: widget.memoryRepository,
        ),
      ),
    );
    if (!mounted || updated == null) return;
    await widget.onRefresh?.call();
  }

  Future<void> _deleteFeedMemory(BuildContext context, _FeedMemory item) async {
    final memory = item.memory;
    final delete = widget.onDelete;
    if (memory == null || delete == null || !_canManageFeedMemory(memory)) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Gönderi silinsin mi?'),
        content: const Text(
          'Gönderi ve ona bağlı yorumlar kaldırılır. Bu işlem geri alınamaz.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: BenTokens.danger,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final deleted = await delete(memory);
    if (!mounted) return;
    if (!deleted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gönderi silinemedi. Tekrar deneyebilirsin.')),
      );
    }
  }

  void _openMemoryMap(BuildContext context, _FeedMemory item) {
    final memory = item.memory;
    if (memory == null || !memory.hasLocation) return;
    if (widget.onOpenMap != null) {
      widget.onOpenMap!(memory);
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Ben3DMapScreen(
          memories: widget.memories,
          worldRepository: widget.worldRepository,
          socialRepository: widget.socialRepository,
          mediaRepository: widget.mediaRepository,
          memoryRepository: widget.memoryRepository,
          connectRepository: widget.connectRepository,
          trustRepository: widget.trustRepository,
          focusMemory: memory,
        ),
      ),
    );
  }

  Future<void> _shareMemory(BuildContext context, _FeedMemory item) async {
    final memory = item.memory;
    if (memory == null) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Align(alignment: Alignment.centerLeft, child: Text('Anıyı paylaş', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900))),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.people_alt_rounded),
              title: const Text('BEN’de gönder'),
              subtitle: const Text('Bir konuşmaya veya kişiye gönder'),
              onTap: () {
                Navigator.pop(sheetContext);
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => MessagesScreen(
                      repository: widget.connectRepository,
                      memoryToShare: memory,
                    ),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.ios_share_rounded),
              title: const Text('Diğer uygulamalar'),
              subtitle: Text(
                memory.type == MemoryType.text
                    ? 'BEN imzalı Yazı kartını görsel olarak paylaş'
                    : 'WhatsApp ve diğer paylaşım seçenekleri',
              ),
              onTap: () async {
                Navigator.pop(sheetContext);
                if (memory.type == MemoryType.text) {
                  await Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => _TextMemoryShareScreen(memory: memory),
                    ),
                  );
                } else {
                  await SharePlus.instance.share(
                    ShareParams(
                      text: 'BEN’de bir anı: ${item.text}\n${item.place}',
                    ),
                  );
                }
              },
            ),
          ]),
        ),
      ),
    );
  }

  Future<void> _toggleRemote(_FeedMemory item, {required bool like}) async {
    final id = int.tryParse(item.id);
    final serverBacked = id != null && item.memory?.ownerId != null;
    final set = like ? _liked : _saved;

    // Pending local drafts have no server owner yet. Published memories always
    // use the authenticated backend as the source of truth.
    if (!serverBacked) {
      if (!mounted) return;
      setState(() {
        if (!set.add(item.id)) set.remove(item.id);
      });
      await _persistSocialState();
      return;
    }

    try {
      final active = like
          ? await widget.memoryRepository.toggleLike(id)
          : await widget.memoryRepository.toggleSave(id);
      if (!mounted) return;
      setState(() {
        if (active) {
          set.add(item.id);
        } else {
          set.remove(item.id);
        }
      });
      await _persistSocialState();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            like
                ? 'Beğeni kaydedilemedi. Bağlantını kontrol edip tekrar dene.'
                : 'Kaydetme işlemi tamamlanamadı. Tekrar dene.',
          ),
        ),
      );
    }
  }

  void _showStoryViewer(BuildContext context, int initialIndex) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Anlar',
      barrierColor: Colors.black.withValues(alpha: .82),
      pageBuilder: (_, _, _) => _StoryViewer(
        people: _people,
        initialIndex: initialIndex,
        memories: {
          for (final memory in [...widget.memories, ...widget.connectionMemories])
            memory.id: memory,
        }.values.toList(),
        socialRepository: widget.socialRepository,
        mediaRepository: widget.mediaRepository,
        memoryRepository: widget.memoryRepository,
        connectRepository: widget.connectRepository,
        trustRepository: widget.trustRepository,
      ),
    );
  }



}


class _DemoStory {
  final String text;
  final String place;
  final IconData icon;
  final Memory? memory;
  const _DemoStory(this.text, this.place, this.icon, {this.memory});
}

class _DemoPerson {
  final String name;
  final String time;
  final IconData icon;
  final List<_DemoStory> stories;
  final String avatarUrl;
  const _DemoPerson(
    this.name,
    this.time,
    this.icon,
    this.stories, {
    this.avatarUrl = '',
  });
}

class _StoryViewer extends StatefulWidget {
  final List<_DemoPerson> people;
  final int initialIndex;
  final List<Memory> memories;
  final SocialRepositoryContract socialRepository;
  final MediaRepositoryContract mediaRepository;
  final MemoryRepositoryContract memoryRepository;
  final ConnectRepositoryContract connectRepository;
  final TrustRepositoryContract trustRepository;

  const _StoryViewer({
    required this.people,
    required this.initialIndex,
    required this.memories,
    required this.socialRepository,
    required this.mediaRepository,
    required this.memoryRepository,
    required this.connectRepository,
    required this.trustRepository,
  });

  @override
  State<_StoryViewer> createState() => _StoryViewerState();
}

class _StoryViewerState extends State<_StoryViewer> with SingleTickerProviderStateMixin {
  late final PageController _peopleController;
  late final AnimationController _progress;
  int _personIndex = 0;
  int _storyIndex = 0;
  int? _pendingStoryIndex;
  bool _openingMemory = false;
  double _verticalDragDistance = 0;
  final Set<String> _settledMediaIds = <String>{};

  @override
  void initState() {
    super.initState();
    _personIndex = widget.initialIndex.clamp(0, widget.people.isEmpty ? 0 : widget.people.length - 1);
    _peopleController = PageController(initialPage: _personIndex);
    _progress = AnimationController(vsync: this, duration: const Duration(seconds: 6))
      ..addStatusListener(_onProgressStatus);
    _restartProgress();
  }

  void _onProgressStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted && !_openingMemory) _goStory(1);
  }

  @override
  void dispose() {
    _progress.dispose();
    _peopleController.dispose();
    super.dispose();
  }

  _DemoPerson? get _person => widget.people.isEmpty ? null : widget.people[_personIndex];

  _DemoStory? get _story {
    final person = _person;
    if (person == null || person.stories.isEmpty) return null;
    return person.stories[_storyIndex.clamp(0, person.stories.length - 1)];
  }

  bool _canResolveStoryMedia(String? source) {
    if (source == null || source.trim().isEmpty) return false;
    if (File(source).existsSync()) return true;
    try {
      widget.mediaRepository.resolveProtectedMedia(source);
      return true;
    } catch (_) {
      return false;
    }
  }

  bool get _currentStoryNeedsMedia {
    final memory = _story?.memory;
    if (memory == null) return false;
    if (memory.type == MemoryType.photo) {
      return (memory.photo?.existsSync() ?? false) ||
          _canResolveStoryMedia(memory.mediaUrl);
    }
    if (memory.type == MemoryType.video) {
      final source = memory.video ?? memory.mediaUrl;
      return _canResolveStoryMedia(source);
    }
    return false;
  }

  void _markMediaSettled(String memoryId) {
    if (!_settledMediaIds.add(memoryId)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _story?.memory?.id != memoryId || _openingMemory) return;
      if (!_progress.isAnimating && _progress.value == 0) _progress.forward();
    });
  }

  void _restartProgress() {
    if (!mounted || _openingMemory) return;
    _progress
      ..stop()
      ..reset();
    final memoryId = _story?.memory?.id;
    if (!_currentStoryNeedsMedia ||
        (memoryId != null && _settledMediaIds.contains(memoryId))) {
      _progress.forward();
    }
  }

  void _goStory(int direction) {
    final person = _person;
    if (person == null || person.stories.isEmpty) return;
    if (direction > 0) {
      if (_storyIndex + 1 < person.stories.length) {
        setState(() => _storyIndex++);
        _restartProgress();
      } else if (_personIndex + 1 < widget.people.length) {
        if (_peopleController.hasClients) {
          _peopleController.nextPage(duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
        }
      } else {
        Navigator.of(context).pop();
      }
      return;
    }
    if (_storyIndex > 0) {
      setState(() => _storyIndex--);
      _restartProgress();
    } else if (_personIndex > 0 && _peopleController.hasClients) {
      _pendingStoryIndex = widget.people[_personIndex - 1].stories.length - 1;
      _peopleController.previousPage(duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
    }
  }

  Future<void> _openCurrentMemory() async {
    final memory = _story?.memory;
    if (memory == null || _openingMemory) return;
    _openingMemory = true;
    _progress.stop();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MemoryFullscreenViewer(
          memory: memory,
          memories: widget.memories,
          socialRepository: widget.socialRepository,
          mediaRepository: widget.mediaRepository,
          memoryRepository: widget.memoryRepository,
          connectRepository: widget.connectRepository,
          trustRepository: widget.trustRepository,
        ),
      ),
    );
    if (!mounted) return;
    _openingMemory = false;
    _restartProgress();
  }

  void _closeOnVerticalSwipe(DragEndDetails details) {
    final velocity = (details.primaryVelocity ?? 0).abs();
    if ((_verticalDragDistance >= 70 || velocity >= 450) && mounted) {
      Navigator.of(context).pop();
    }
    _verticalDragDistance = 0;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.people.isEmpty || _person == null || _story == null) {
      return Material(
        color: Colors.black,
        child: SafeArea(
          child: Stack(
            children: [
              const Center(child: Text('Henüz AN yok.', style: TextStyle(color: Colors.white))),
              Positioned(
                top: 12, right: 12,
                child: IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    return Material(
      color: Colors.black,
      child: SafeArea(
        child: PageView.builder(
            controller: _peopleController,
            itemCount: widget.people.length,
            onPageChanged: (index) {
              final requested = _pendingStoryIndex;
              setState(() {
                _personIndex = index;
                _storyIndex = (requested ?? 0).clamp(0, widget.people[index].stories.length - 1);
                _pendingStoryIndex = null;
              });
              _restartProgress();
            },
            itemBuilder: (context, index) {
              final person = widget.people[index];
              final storyIndex = index == _personIndex ? _storyIndex : 0;
              final story = person.stories[storyIndex.clamp(0, person.stories.length - 1)];
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: (_) => _verticalDragDistance = 0,
                onVerticalDragUpdate: (details) {
                  _verticalDragDistance += details.delta.dy.abs();
                },
                onVerticalDragEnd: _closeOnVerticalSwipe,
                onTapUp: (details) {
                  final width = MediaQuery.sizeOf(context).width;
                  if (details.localPosition.dx < width * .30) {
                    _goStory(-1);
                  } else if (details.localPosition.dx > width * .70) {
                    _goStory(1);
                  } else {
                    _openCurrentMemory();
                  }
                },
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Container(
                        margin: const EdgeInsets.fromLTRB(10, 10, 10, 18),
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              BenTokens.panel,
                              Color.lerp(BenTokens.ink, BenTokens.gold, (index + 1) / (widget.people.length + 1))!,
                            ],
                          ),
                          borderRadius: BorderRadius.circular(30),
                        ),
                        child: story.memory?.photo != null && story.memory!.photo!.existsSync()
                            ? Image.file(
                                story.memory!.photo!,
                                fit: BoxFit.cover,
                                frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                                  if (frame != null || wasSynchronouslyLoaded) {
                                    _markMediaSettled(story.memory!.id);
                                  }
                                  return frame == null && !wasSynchronouslyLoaded
                                      ? const _MediaLoadingPlaceholder(color: BenTokens.panel)
                                      : child;
                                },
                                errorBuilder: (_, _, _) {
                                  _markMediaSettled(story.memory!.id);
                                  return CustomPaint(
                                    painter: _MemoryVisualPainter(base: BenTokens.panel, icon: story.icon),
                                  );
                                },
                              )
                            : story.memory?.type == MemoryType.photo && _canResolveStoryMedia(story.memory?.mediaUrl)
                                ? Image.network(
                                    widget.mediaRepository.resolveProtectedMedia(story.memory!.mediaUrl!).uri.toString(),
                                    headers: widget.mediaRepository.resolveProtectedMedia(story.memory!.mediaUrl!).headers,
                                    fit: BoxFit.cover,
                                    frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                                      if (frame != null || wasSynchronouslyLoaded) {
                                        _markMediaSettled(story.memory!.id);
                                      }
                                      return frame == null && !wasSynchronouslyLoaded
                                          ? const _MediaLoadingPlaceholder(color: BenTokens.panel)
                                          : child;
                                    },
                                    errorBuilder: (_, _, _) {
                                      _markMediaSettled(story.memory!.id);
                                      return CustomPaint(
                                        painter: _MemoryVisualPainter(base: BenTokens.panel, icon: story.icon),
                                      );
                                    },
                                  )
                                : story.memory?.type == MemoryType.video &&
                                        _canResolveStoryMedia(story.memory!.video ?? story.memory!.mediaUrl)
                                    ? _LocalVideoPreview(
                                        key: ValueKey('story-video-${story.memory!.id}'),
                                        mediaRepository: widget.mediaRepository,
                                        enabled: index == _personIndex,
                                        path: story.memory!.video ?? story.memory!.mediaUrl!,
                                        fallbackColor: BenTokens.panel,
                                        icon: story.icon,
                                        onSettled: () => _markMediaSettled(story.memory!.id),
                                      )
                                    : Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          Icon(story.icon, size: 118, color: Colors.white.withValues(alpha: .12)),
                                          Container(
                                            width: 96, height: 104,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(color: BenTokens.gold.withValues(alpha: .55), width: 1.5),
                                              color: Colors.black.withValues(alpha: .16),
                                            ),
                                            child: Icon(story.icon, size: 38, color: Colors.white.withValues(alpha: .62)),
                                          ),
                                        ],
                                      ),
                      ),
                    ),
                    if (story.memory?.type == MemoryType.video)
                      const Positioned.fill(
                        child: IgnorePointer(child: Center(child: _PlayOrb())),
                      ),
                    Positioned(
                      top: 18, left: 20, right: 20,
                      child: Row(
                        children: [
                          Expanded(
                            child: AnimatedBuilder(
                              animation: _progress,
                              builder: (context, _) => Row(
                                children: [
                                  for (int i = 0; i < person.stories.length; i++)
                                    Expanded(
                                      child: Container(
                                        height: 3,
                                        margin: EdgeInsets.only(right: i == person.stories.length - 1 ? 0 : 4),
                                        decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(99)),
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: FractionallySizedBox(
                                            widthFactor: i < storyIndex
                                                ? 1
                                                : i == storyIndex && index == _personIndex
                                                    ? _progress.value
                                                    : 0,
                                            child: Container(
                                              decoration: BoxDecoration(color: BenTokens.gold, borderRadius: BorderRadius.circular(99)),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: const Icon(Icons.close_rounded, color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 22, top: 65,
                      child: Row(
                        children: [
                          Container(
                            width: 42, height: 42,
                            decoration: const BoxDecoration(color: BenTokens.gold, shape: BoxShape.circle),
                            clipBehavior: Clip.antiAlias,
                            child: person.avatarUrl.trim().isNotEmpty
                                ? Image.network(
                                    person.avatarUrl, fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Icon(person.icon, color: BenTokens.ink),
                                  )
                                : Icon(person.icon, color: BenTokens.ink),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(person.name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                              Text('${person.time} • AN', style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Positioned(
                      left: 26, right: 26, bottom: 34,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(story.text, style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w900, height: 1.12)),
                          const SizedBox(height: 9),
                          Row(
                            children: [
                              const Icon(Icons.auto_stories_rounded, color: BenTokens.gold, size: 16),
                              const SizedBox(width: 6),
                              const Text('STORY • 24 SAAT', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w800, fontSize: 11)),
                              const Spacer(),
                              Flexible(
                                child: Text('📍 ${story.place}', maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
    );
  }
}

class _FeedMemory {
  final String id;
  final String user;
  final String avatarUrl;
  final String place;
  final String text;
  final MemoryType kind;
  final IconData visualIcon;
  final Color visualColor;
  final int likes;
  final int comments;
  final int saves;
  final String time;
  final Memory? memory;

  const _FeedMemory({required this.id, required this.user, required this.avatarUrl, required this.place, required this.text, required this.kind, required this.visualIcon, required this.visualColor, required this.likes, required this.comments, required this.saves, required this.time, this.memory});

  factory _FeedMemory.fromReal(Memory memory) => _FeedMemory(id: memory.id, user: memory.ownerUsername ?? AuthService.currentUser?.username ?? 'BEN', avatarUrl: memory.ownerAvatarUrl ?? AuthService.currentUser?.avatarUrl ?? '', place: memory.hasLocation ? 'Konumlu anı' : 'BEN', text: memory.hasText ? memory.text! : 'Yeni bir an bıraktım.', kind: memory.type, visualIcon: switch (memory.type) { MemoryType.photo => Icons.photo_rounded, MemoryType.video => Icons.play_circle_fill_rounded, MemoryType.music => Icons.music_note_rounded, MemoryType.location => Icons.location_on_rounded, MemoryType.text => Icons.notes_rounded }, visualColor: BenTokens.panel, likes: memory.likesCount, comments: memory.commentsCount, saves: memory.savesCount, time: _relative(memory.createdAt), memory: memory);

  static String _relative(DateTime value) {
    final d = DateTime.now().difference(value);
    if (d.inMinutes < 1) return 'şimdi';
    if (d.inMinutes < 60) return '${d.inMinutes} dk önce';
    if (d.inHours < 24) return '${d.inHours} sa önce';
    return '${d.inDays} gün önce';
  }
}

class _LiveMemoryCard extends StatefulWidget {
  final _FeedMemory item;
  final bool isActive;
  final MediaRepositoryContract mediaRepository;
  final SocialRepositoryContract socialRepository;
  final bool liked;
  final bool saved;
  final VoidCallback onLike;
  final VoidCallback onSave;
  final VoidCallback onOpen;
  final VoidCallback? onOpenMap;
  final VoidCallback onShare;
  final bool canManage;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _LiveMemoryCard({
    super.key,
    required this.item,
    this.isActive = false,
    required this.mediaRepository,
    required this.socialRepository,
    required this.liked,
    required this.saved,
    required this.onLike,
    required this.onSave,
    required this.onOpen,
    required this.onShare,
    required this.canManage,
    required this.onEdit,
    required this.onDelete,
    this.onOpenMap,
  });

  @override
  State<_LiveMemoryCard> createState() => _LiveMemoryCardState();
}

class _LiveMemoryCardState extends State<_LiveMemoryCard> {
  final TextEditingController _commentController = TextEditingController();
  List<_InlineComment> _comments = <_InlineComment>[];
  bool _commentsOpen = false;
  bool _loadingComments = false;
  bool _sending = false;
  int _commentCount = 0;

  String get _key =>
      'ben_comments_memory_${widget.item.id}_user_${AuthService.currentUser?.id ?? 0}';

  ProtectedMediaRequest? _resolveMedia(String? source) {
    if (source == null || source.trim().isEmpty || File(source).existsSync()) {
      return null;
    }
    try {
      return widget.mediaRepository.resolveProtectedMedia(source);
    } catch (_) {
      return null;
    }
  }
  String get _name => AuthService.currentUser?.username.trim().isNotEmpty == true ? AuthService.currentUser!.username : 'BEN';

  @override
  void initState() {
    super.initState();
    _commentCount = widget.item.comments;
  }

  @override
  void didUpdateWidget(covariant _LiveMemoryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      // PageView may reuse this State for another memory. Never carry the
      // previous memory's inline comments into the newly displayed card.
      _comments = <_InlineComment>[];
      _commentsOpen = false;
      _loadingComments = false;
      _sending = false;
      _commentController.clear();
      _commentCount = widget.item.comments;
    } else if (oldWidget.item.comments != widget.item.comments) {
      _commentCount = widget.item.comments;
    }
  }

  @override
  void dispose() {
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _toggleComments() async {
    setState(() => _commentsOpen = !_commentsOpen);
    if (_commentsOpen && _comments.isEmpty) await _loadComments();
  }

  Future<void> _loadComments() async {
    if (_loadingComments) return;
    setState(() => _loadingComments = true);
    final id = int.tryParse(widget.item.id);
    final list = <_InlineComment>[];
    var loadedFromServer = false;

    if (id != null) {
      try {
        final rows = await widget.socialRepository.listMemoryComments(id);
        for (final row in rows) {
          final rawMemoryId = row['memory_id'] ?? row['memoryId'];
          if (rawMemoryId == null || '$rawMemoryId' != widget.item.id) {
            continue;
          }
          final comment = _InlineComment.fromJson(row);
          if (comment.id == null || comment.text.trim().isEmpty) continue;
          list.add(comment);
        }
        loadedFromServer = true;
      } catch (_) {
        // Keep only comments previously confirmed by the backend.
      }
    }

    if (!loadedFromServer) {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is List) {
            for (final rawComment in decoded.whereType<Map>()) {
              final comment = _InlineComment.fromJson(
                Map<String, dynamic>.from(rawComment),
              );
              if (comment.memoryId != widget.item.id) continue;
              if (comment.text.trim().isEmpty) continue;
              if (id != null && comment.id == null) continue;
              list.add(comment);
            }
          }
        } catch (_) {}
      }
    }

    if (!mounted) return;
    setState(() {
      _comments = list;
      _loadingComments = false;
      if (id == null || loadedFromServer) {
        _commentCount = list.length;
      }
    });
    await _persistComments();
  }

  Future<void> _persistComments() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(_comments.map((e) => e.toJson()).toList()));
  }

  Future<void> _submitComment() async {
    final text = _commentController.text.trim();
    if (text.isEmpty || _sending) return;

    final id = int.tryParse(widget.item.id);
    final serverBacked = id != null && widget.item.memory?.ownerId != null;
    final comment = _InlineComment(
      text,
      memoryId: widget.item.id,
      username: _name,
      createdAt: DateTime.now(),
    );

    if (serverBacked) {
      setState(() => _sending = true);
      try {
        comment.id = await widget.socialRepository.createComment(
          memoryId: id,
          body: text,
        );
      } catch (_) {
        if (!mounted) return;
        setState(() => _sending = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Yorum gönderilemedi. Metnin korunuyor; tekrar deneyebilirsin.'),
          ),
        );
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      _comments.add(comment);
      _commentCount++;
      _commentController.clear();
      _sending = false;
    });
    await _persistComments();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final commentCount = _commentCount;
    final serverLiked = widget.item.memory?.isFavorite ?? false;
    final serverSaved = widget.item.memory?.isPinned ?? false;
    final likeCount = (widget.item.likes +
            (widget.liked == serverLiked ? 0 : (widget.liked ? 1 : -1)))
        .clamp(0, 0x7fffffff);
    final saveCount = (widget.item.saves +
            (widget.saved == serverSaved ? 0 : (widget.saved ? 1 : -1)))
        .clamp(0, 0x7fffffff);
    final memory = widget.item.memory;
    final hasDedicatedArtwork = memory != null &&
        (memory.type == MemoryType.text ||
            memory.type == MemoryType.music ||
            memory.type == MemoryType.location);
    final photoRequest = memory?.type == MemoryType.photo
        ? _resolveMedia(memory?.mediaUrl)
        : null;
    return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [BenTokens.panel, BenTokens.navy, BenTokens.night],
          ),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: BenTokens.cyan.withValues(alpha: .20)),
          boxShadow: [
            BoxShadow(color: BenTokens.cyan.withValues(alpha: .06), blurRadius: 25, offset: const Offset(-5, 9)),
            BoxShadow(color: BenTokens.cyan.withValues(alpha: .08), blurRadius: 22, offset: const Offset(5, -4)),
            BoxShadow(color: Colors.black.withValues(alpha: dark ? .34 : .10), blurRadius: 28, offset: const Offset(0, 14)),
          ],
        ),
        child: Column(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: widget.onOpen,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                  if (memory?.photo != null && memory!.photo!.existsSync())
                    Image.file(
                      memory.photo!,
                      fit: BoxFit.cover,
                      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) =>
                          frame == null && !wasSynchronouslyLoaded
                              ? _MediaLoadingPlaceholder(color: widget.item.visualColor)
                              : child,
                      errorBuilder: (_, __, ___) => CustomPaint(
                        painter: _MemoryVisualPainter(base: widget.item.visualColor, icon: widget.item.visualIcon),
                      ),
                    )
                  else if (photoRequest != null)
                    Image.network(
                      photoRequest.uri.toString(),
                      headers: photoRequest.headers,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        final total = progress.expectedTotalBytes;
                        final fraction = total == null
                            ? null
                            : progress.cumulativeBytesLoaded / total;
                        return _MediaLoadingPlaceholder(
                          color: widget.item.visualColor,
                          progress: fraction,
                        );
                      },
                      errorBuilder: (_, __, ___) => CustomPaint(
                        painter: _MemoryVisualPainter(base: widget.item.visualColor, icon: widget.item.visualIcon),
                      ),
                    )
                  else if (memory?.hasVideo == true && memory!.video != null)
                    _LocalVideoPreview(
                      mediaRepository: widget.mediaRepository,
                      path: memory.video!,
                      enabled: widget.isActive,
                      fallbackColor: widget.item.visualColor,
                      icon: widget.item.visualIcon,
                    )
                  else if (memory?.type == MemoryType.text)
                    Positioned.fill(child: _FeedTextArtwork(memory: memory!))
                  else if (memory?.type == MemoryType.music)
                    Positioned.fill(child: _FeedMusicArtwork(memory: memory!))
                  else if (memory?.type == MemoryType.location)
                    Positioned.fill(child: _FeedPlaceArtwork(memory: memory!))
                  else
                    CustomPaint(painter: _MemoryVisualPainter(base: widget.item.visualColor, icon: widget.item.visualIcon)),
                  if (!hasDedicatedArtwork)
                    DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black.withValues(alpha: .10), Colors.black.withValues(alpha: .05), Colors.black.withValues(alpha: .72)]))),
                  Positioned(
                    top: 12,
                    left: 13,
                    right: 13,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: .48),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: Colors.white.withValues(alpha: .12)),
                      ),
                      child: Row(
                      children: [
                        _Avatar(name: widget.item.user, avatarUrl: widget.item.avatarUrl),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.item.user,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -.1,
                                ),
                              ),
                              Text(
                                widget.item.time,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .30),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: Colors.white24),
                          ),
                          child: Text(
                            _typeLabel(widget.item.kind),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        if (widget.canManage) ...[
                          const SizedBox(width: 3),
                          PopupMenuButton<String>(
                            tooltip: 'Gönderi seçenekleri',
                            padding: EdgeInsets.zero,
                            iconSize: 20,
                            color: BenTokens.panel,
                            icon: const Icon(
                              Icons.more_horiz_rounded,
                              color: Colors.white,
                            ),
                            onSelected: (value) {
                              if (value == 'edit') {
                                widget.onEdit();
                              } else if (value == 'delete') {
                                widget.onDelete();
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem<String>(
                                value: 'edit',
                                child: Row(
                                  children: [
                                    Icon(Icons.edit_outlined, size: 18),
                                    SizedBox(width: 9),
                                    Text('Düzenle'),
                                  ],
                                ),
                              ),
                              PopupMenuItem<String>(
                                value: 'delete',
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.delete_outline_rounded,
                                      size: 18,
                                      color: BenTokens.danger,
                                    ),
                                    SizedBox(width: 9),
                                    Text('Sil'),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                      ),
                    ),
                  ),
                  if (!hasDedicatedArtwork)
                    Positioned(
                      left: 15,
                      right: 15,
                      bottom: 12,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            const Icon(Icons.place_rounded, color: BenTokens.gold, size: 15),
                            const SizedBox(width: 5),
                            Expanded(child: Text(widget.item.place, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis)),
                          ]),
                          const SizedBox(height: 5),
                          Text(widget.item.text, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, height: 1.08, letterSpacing: -.4), maxLines: 2, overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                  if (widget.item.kind == MemoryType.video) const Center(child: _PlayOrb()),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
              child: Row(children: [
                _SocialActionButton(icon: BENDartIcon(active: widget.liked), label: '$likeCount', active: widget.liked, onTap: widget.onLike),
                _SocialActionButton(icon: BENFeatherIcon(active: _commentsOpen), label: '$commentCount', active: _commentsOpen, onTap: _toggleComments),
                _ActionButton(icon: widget.saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, label: '$saveCount', active: widget.saved, activeColor: BenTokens.gold, onTap: widget.onSave),
                _ActionButton(icon: Icons.ios_share_rounded, label: 'Paylaş', onTap: widget.onShare),
                const Spacer(),
                _MapMemoryButton(onTap: widget.onOpenMap),
              ]),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              child: _commentsOpen
                  ? Container(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: Column(children: [
                        if (_loadingComments)
                          const Padding(padding: EdgeInsets.all(10), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                        else if (_comments.isNotEmpty)
                          ..._comments.reversed.take(2).map((c) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [_Avatar(name: c.username, size: 27), const SizedBox(width: 8), Expanded(child: Text('${c.username}: ${c.text}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: BenTokens.white)))]))),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _commentController,
                                style: const TextStyle(color: BenTokens.white, fontSize: 12),
                                minLines: 1,
                                maxLines: 1,
                                textInputAction: TextInputAction.send,
                                onSubmitted: (_) => _submitComment(),
                                decoration: InputDecoration(
                                  hintText: 'Bu ana bir iz bırak…',
                                  isDense: true,
                                  filled: true,
                                  fillColor: BenTokens.panel2,
                                  hintStyle: const TextStyle(color: BenTokens.muted),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(15),
                                    borderSide: BorderSide.none,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 11,
                                    vertical: 8,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            IconButton.filled(
                              onPressed: _sending ? null : _submitComment,
                              icon: _sending
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.arrow_upward_rounded, size: 18),
                            ),
                          ],
                        ),
                      ]),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
  }

  String _typeLabel(MemoryType type) => switch (type) { MemoryType.photo => 'FOTO', MemoryType.video => 'VİDEO', MemoryType.text => 'YAZI', MemoryType.music => 'MÜZİK', MemoryType.location => 'KONUM' };
}

class _InlineComment {
  final String text;
  final String username;
  final String? memoryId;
  final DateTime createdAt;
  int? id;
  _InlineComment(
    this.text, {
    this.id,
    this.memoryId,
    required this.username,
    required this.createdAt,
  });
  Map<String, dynamic> toJson() => {
        'body': text,
        'username': username,
        'created_at': createdAt.toIso8601String(),
        if (id != null) 'id': id,
        if (memoryId != null) 'memory_id': memoryId,
      };
  factory _InlineComment.fromJson(Map<String, dynamic> json) => _InlineComment(
        '${json['body'] ?? ''}',
        id: int.tryParse('${json['id'] ?? ''}'),
        memoryId: '${json['memory_id'] ?? json['memoryId'] ?? ''}'.trim().isEmpty ? null : '${json['memory_id'] ?? json['memoryId']}',
        username: '${json['username'] ?? 'BEN'}',
        createdAt: DateTime.tryParse('${json['created_at'] ?? json['updated_at'] ?? ''}') ?? DateTime.now(),
      );
}

class _LocalVideoPreview extends StatefulWidget {
  final MediaRepositoryContract mediaRepository;
  final String path;
  final bool enabled;
  final Color fallbackColor;
  final IconData icon;
  final VoidCallback? onSettled;

  const _LocalVideoPreview({
    super.key,
    required this.mediaRepository,
    required this.path,
    this.enabled = true,
    required this.fallbackColor,
    required this.icon,
    this.onSettled,
  });

  @override
  State<_LocalVideoPreview> createState() => _LocalVideoPreviewState();
}

class _LocalVideoPreviewState extends State<_LocalVideoPreview> {
  VideoPlayerController? _controller;
  bool _loading = true;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _loading = widget.enabled;
    if (widget.enabled) unawaited(_init());
  }

  @override
  void didUpdateWidget(covariant _LocalVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path == widget.path && oldWidget.enabled == widget.enabled) return;
    _loadGeneration++;
    final previous = _controller;
    _controller = null;
    _loading = widget.enabled;
    unawaited(previous?.dispose());
    if (widget.enabled) unawaited(_init());
  }

  Future<void> _init() async {
    if (!widget.enabled) return;
    final generation = ++_loadGeneration;
    final file = File(widget.path);
    final isLocalFile = await file.exists();
    if (!mounted || generation != _loadGeneration || !widget.enabled) return;

    VideoPlayerController? created;
    try {
      final request = isLocalFile
          ? null
          : widget.mediaRepository.resolveProtectedMedia(widget.path);
      final next = isLocalFile
          ? VideoPlayerController.file(file)
          : VideoPlayerController.networkUrl(
              request!.uri,
              httpHeaders: request.headers,
            );
      created = next;
      await next.initialize();
      await next.setVolume(0);
      if (!mounted || generation != _loadGeneration || !widget.enabled) {
        await next.dispose();
        return;
      }
      setState(() {
        _controller = next;
        _loading = false;
      });
      widget.onSettled?.call();
    } catch (_) {
      await created?.dispose();
      if (mounted && generation == _loadGeneration) {
        setState(() => _loading = false);
        widget.onSettled?.call();
      }
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      if (_loading) {
        return ColoredBox(
          color: widget.fallbackColor,
          child: const Center(
            child: CircularProgressIndicator(color: BenTokens.cyan),
          ),
        );
      }
      return CustomPaint(
        painter: _MemoryVisualPainter(
          base: widget.fallbackColor,
          icon: widget.icon,
        ),
      );
    }
    return FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: controller.value.size.width,
        height: controller.value.size.height,
        child: VideoPlayer(controller),
      ),
    );
  }
}

class _MediaLoadingPlaceholder extends StatelessWidget {
  final Color color;
  final double? progress;

  const _MediaLoadingPlaceholder({
    required this.color,
    this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final value = progress?.clamp(0.0, 1.0).toDouble();
    return ColoredBox(
      color: color,
      child: Center(
        child: SizedBox(
          width: 28,
          height: 28,
          child: CircularProgressIndicator(
            value: value,
            strokeWidth: 2.4,
            color: BenTokens.cyan,
            backgroundColor: Colors.white24,
          ),
        ),
      ),
    );
  }
}

class _LiveBackdropPainter extends CustomPainter {
  final double phase;
  final bool dark;
  _LiveBackdropPainter({required this.phase, required this.dark});

  static const _stars = <(double, double, double)>[
    (.07, .12, .8), (.19, .26, 1.1), (.34, .08, .7), (.49, .19, .9),
    (.63, .11, .7), (.78, .23, 1.0), (.92, .13, .8), (.11, .49, .7),
    (.29, .61, .9), (.44, .43, .7), (.72, .53, 1.0), (.88, .68, .8),
    (.16, .83, .7), (.57, .78, .8), (.81, .91, .7), (.39, .94, .6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = phase * math.pi * 2;
    final glow = [
      (Offset(size.width * .18, size.height * .22), size.width * .48,
          BenTokens.red.withValues(alpha: dark ? .085 : .045)),
      (Offset(size.width * .86, size.height * .46), size.width * .42,
          BenTokens.cyan.withValues(alpha: dark ? .075 : .035)),
      (Offset(size.width * .55, size.height * .86), size.width * .35,
          BenTokens.redBright.withValues(alpha: dark ? .035 : .018)),
    ];
    for (final g in glow) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [g.$3, g.$3.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: g.$1, radius: g.$2));
      canvas.drawCircle(g.$1, g.$2, paint);
    }

    final orbit = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = BenTokens.cyan.withValues(alpha: dark ? .065 : .04);
    final goldOrbit = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7
      ..color = BenTokens.gold.withValues(alpha: dark ? .045 : .025);
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * .82, size.height * .28),
        width: size.width * 1.08,
        height: size.height * .27,
      ),
      3.0 + .012 * math.sin(t),
      2.05,
      false,
      orbit,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * .13, size.height * .63),
        width: size.width * .82,
        height: size.height * .22,
      ),
      5.0,
      1.55,
      false,
      goldOrbit,
    );

    for (final star in _stars) {
      final p = Offset(size.width * star.$1, size.height * star.$2);
      final radius = star.$3;
      canvas.drawCircle(
        p,
        radius,
        Paint()..color = Colors.white.withValues(alpha: dark ? .24 : .13),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LiveBackdropPainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.dark != dark;
}

class _FeedTextArtwork extends StatelessWidget {
  const _FeedTextArtwork({required this.memory});

  final Memory memory;

  @override
  Widget build(BuildContext context) {
    final style = MemoryTextCardStyle.fromKey(memory.textCardStyle);
    final title = memory.title?.trim() ?? '';
    final body = (memory.text ?? '').trim();
    return BENTextCardFrame(
      backgroundColor: style.background,
      padding: const EdgeInsets.fromLTRB(23, 86, 23, 70),
      borderRadius: 22,
      child: Stack(
        children: [
          Positioned(
            right: -5,
            top: 10,
            child: Icon(
              Icons.format_quote_rounded,
              size: 124,
              color: style.accent.withValues(alpha: .10),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: style.avatarBackground, shape: BoxShape.circle),
                  child: Icon(Icons.edit_note_rounded, color: style.accent, size: 18),
                ),
                const SizedBox(width: 9),
                Text(
                  'BEN  ·  YAZI KARTI',
                  style: TextStyle(
                    color: style.accent,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.25,
                  ),
                ),
              ]),
              const SizedBox(height: 24),
              if (title.isNotEmpty) ...[
                Text(
                  title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: style.foreground,
                    fontSize: 25,
                    height: 1.12,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -.5,
                  ),
                ),
                const SizedBox(height: 17),
              ],
              Expanded(
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Text(
                    body,
                    maxLines: 9,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: style.foreground,
                      fontSize: title.isEmpty ? 25 : 20,
                      height: 1.48,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -.25,
                    ),
                  ),
                ),
              ),
              Container(height: 1, color: style.divider),
              const SizedBox(height: 11),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  style.label.toUpperCase(),
                  style: TextStyle(
                    color: style.accent,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .8,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FeedMusicArtwork extends StatelessWidget {
  const _FeedMusicArtwork({required this.memory});

  final Memory memory;

  @override
  Widget build(BuildContext context) {
    final title = memory.title?.trim().isNotEmpty == true
        ? memory.title!.trim()
        : 'Bir sesin hikâyesi';
    final story = (memory.text ?? memory.description ?? '').trim();
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0B2633), Color(0xFF101A2B), Color(0xFF1A1731)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -45,
            top: 105,
            child: Container(
              width: 245,
              height: 245,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [Color(0x3340D8DD), Color(0x115C70D9), Colors.transparent],
                ),
              ),
            ),
          ),
          Positioned(
            right: 18,
            top: 155,
            child: Container(
              width: 154,
              height: 154,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const RadialGradient(
                  colors: [Color(0xFF4A5968), Color(0xFF171C27), Color(0xFF070B11)],
                  stops: [0, .50, 1],
                ),
                border: Border.all(color: BenTokens.cyan.withValues(alpha: .38), width: 1.4),
                boxShadow: [
                  BoxShadow(color: BenTokens.cyan.withValues(alpha: .16), blurRadius: 28, spreadRadius: 2),
                ],
              ),
              child: Center(
                child: Container(
                  width: 43,
                  height: 43,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [BenTokens.cyan, Color(0xFF3C83D8)]),
                  ),
                  child: const Icon(Icons.music_note_rounded, color: BenTokens.ink, size: 24),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(23, 92, 18, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(children: [
                  Icon(Icons.graphic_eq_rounded, color: BenTokens.cyan, size: 17),
                  SizedBox(width: 7),
                  Text('BEN MUSIC', style: TextStyle(color: BenTokens.cyan, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.6)),
                ]),
                const SizedBox(height: 36),
                SizedBox(
                  width: 205,
                  child: Text(
                    title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 25, height: 1.08, fontWeight: FontWeight.w900, letterSpacing: -.5),
                  ),
                ),
                if (story.isNotEmpty) ...[
                  const SizedBox(height: 9),
                  SizedBox(
                    width: 205,
                    child: Text(story, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFB9CBD2), fontSize: 12, height: 1.42)),
                  ),
                ],
                const Spacer(),
                const SizedBox(width: 150, height: 26, child: CustomPaint(painter: _FeedWaveformPainter())),
                const SizedBox(height: 8),
                const Text('BU ANI DİNLE', style: TextStyle(color: BenTokens.cyanSoft, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1.2)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeedWaveformPainter extends CustomPainter {
  const _FeedWaveformPainter();

  static const heights = <double>[.26,.48,.72,.38,.88,.56,.32,.74,.96,.44,.62,.83,.35,.68,.92,.50,.31,.76,.58,.40,.82,.48];
  
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = BenTokens.cyan.withValues(alpha: .88);
    const spacing = 4.0;
    final width = (size.width - spacing * (heights.length - 1)) / heights.length;
    for (var i = 0; i < heights.length; i++) {
      final h = size.height * heights[i];
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * (width + spacing), (size.height - h) / 2, width, h),
          const Radius.circular(3),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FeedWaveformPainter oldDelegate) => false;
}

class _FeedPlaceArtwork extends StatelessWidget {
  const _FeedPlaceArtwork({required this.memory});

  final Memory memory;

  @override
  Widget build(BuildContext context) {
    final title = memory.title?.trim().isNotEmpty == true
        ? memory.title!.trim()
        : 'Bir yerde bıraktığın anı';
    final story = (memory.description ?? memory.text ?? '').trim();
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0D282E), Color(0xFF111C2A), Color(0xFF0B1420)],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(child: CustomPaint(painter: _FeedPlaceGridPainter())),
          Positioned(
            right: 20,
            top: 150,
            child: Container(
              width: 116,
              height: 116,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: BenTokens.cyan.withValues(alpha: .22), width: 1.2),
              ),
              child: Center(
                child: Container(
                  width: 70,
                  height: 70,
                  decoration: BoxDecoration(
                    color: BenTokens.cyan.withValues(alpha: .10),
                    shape: BoxShape.circle,
                    border: Border.all(color: BenTokens.cyan.withValues(alpha: .35)),
                  ),
                  child: const Icon(Icons.location_on_rounded, color: BenTokens.cyan, size: 38),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(23, 92, 23, 30),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(children: [
                  Icon(Icons.explore_rounded, color: BenTokens.cyan, size: 16),
                  SizedBox(width: 7),
                  Text('BEN PLACES', style: TextStyle(color: BenTokens.cyan, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
                ]),
                const SizedBox(height: 35),
                SizedBox(
                  width: 240,
                  child: Text(title, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 25, height: 1.1, fontWeight: FontWeight.w900, letterSpacing: -.45)),
                ),
                if (story.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(width: 230, child: Text(story, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFFB9CDD0), fontSize: 12, height: 1.42))),
                ],
                const Spacer(),
                if (memory.hasLocation)
                  Row(children: [
                    const Icon(Icons.my_location_rounded, color: BenTokens.cyan, size: 13),
                    const SizedBox(width: 6),
                    Text('${memory.latitude!.toStringAsFixed(4)}, ${memory.longitude!.toStringAsFixed(4)}', style: const TextStyle(color: Color(0xFFB9CDD0), fontSize: 11, fontWeight: FontWeight.w700)),
                  ]),
                const SizedBox(height: 7),
                const Text('BU YERDE BİR ANI VAR', style: TextStyle(color: BenTokens.cyanSoft, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FeedPlaceGridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = BenTokens.cyan.withValues(alpha: .075)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path()
      ..moveTo(size.width * .58, 0)
      ..lineTo(size.width * .44, size.height * .24)
      ..lineTo(size.width * .59, size.height * .40)
      ..lineTo(size.width * .52, size.height * .59)
      ..lineTo(size.width * .74, size.height)
      ..moveTo(size.width, size.height * .28)
      ..lineTo(size.width * .76, size.height * .37)
      ..lineTo(size.width * .88, size.height * .58)
      ..lineTo(size.width * .68, size.height * .73)
      ..moveTo(0, size.height * .58)
      ..lineTo(size.width * .24, size.height * .50)
      ..lineTo(size.width * .39, size.height * .67);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _FeedPlaceGridPainter oldDelegate) => false;
}

class _MemoryVisualPainter extends CustomPainter {
  final Color base;
  final IconData icon;
  _MemoryVisualPainter({required this.base, required this.icon});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bg = Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [base, Color.lerp(base, Colors.black, .65)!]).createShader(rect);
    canvas.drawRect(rect, bg);
    final p = Paint()..style = PaintingStyle.fill;
    p.color = Colors.white.withValues(alpha: .07);
    for (int i = -2; i < 7; i++) {
      final x = size.width * .18 * i;
      canvas.save();
      canvas.translate(x, 0);
      canvas.rotate(-.35);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, size.height * .15, size.width * .42, size.height * .9), const Radius.circular(40)), p);
      canvas.restore();
    }
    p.color = BenTokens.red.withValues(alpha: .18);
    canvas.drawCircle(Offset(size.width * .72, size.height * .34), size.width * .24, p);
    p.color = BenTokens.cyan.withValues(alpha: .12);
    canvas.drawCircle(Offset(size.width * .27, size.height * .72), size.width * .17, p);
    p.color = Colors.white.withValues(alpha: .07);
    canvas.drawCircle(Offset(size.width * .72, size.height * .34), size.width * .13, p);

    final tracePaint = Paint()
      ..color = BenTokens.cyan.withValues(alpha: .18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final trace = Path()
      ..moveTo(size.width * .02, size.height * .24)
      ..lineTo(size.width * .20, size.height * .24)
      ..lineTo(size.width * .28, size.height * .31)
      ..lineTo(size.width * .28, size.height * .43)
      ..lineTo(size.width * .43, size.height * .43)
      ..moveTo(size.width * .98, size.height * .68)
      ..lineTo(size.width * .82, size.height * .68)
      ..lineTo(size.width * .74, size.height * .76)
      ..lineTo(size.width * .61, size.height * .76);
    canvas.drawPath(trace, tracePaint);
    final tp = TextPainter(text: TextSpan(text: String.fromCharCode(icon.codePoint), style: TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: 70, color: Colors.white.withValues(alpha: .13))), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, Offset(size.width * .12, size.height * .34));
  }

  @override
  bool shouldRepaint(covariant _MemoryVisualPainter oldDelegate) => oldDelegate.base != base || oldDelegate.icon != icon;
}

class _PlayOrb extends StatelessWidget {
  const _PlayOrb();
  @override
  Widget build(BuildContext context) => Container(width: 68, height: 68, decoration: BoxDecoration(color: Colors.black.withValues(alpha: .38), shape: BoxShape.circle, border: Border.all(color: Colors.white38, width: 1.5)), child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 38));
}

class _Avatar extends StatelessWidget {
  final String name;
  final String avatarUrl;
  final double size;
  const _Avatar({required this.name, this.avatarUrl = '', this.size = 39});
  @override
  Widget build(BuildContext context) {
    final safeName = name.trim().isEmpty ? 'B' : name.trim();
    return Container(width: size, height: size, clipBehavior: Clip.antiAlias, decoration: const BoxDecoration(color: BenTokens.gold, shape: BoxShape.circle), child: avatarUrl.startsWith('http') ? Image.network(avatarUrl, fit: BoxFit.cover, errorBuilder: (_, __, ___) => _initials(safeName)) : _initials(safeName));
  }
  Widget _initials(String safeName) => Center(child: Text(safeName.substring(0, 1).toUpperCase(), style: TextStyle(color: BenTokens.ink, fontWeight: FontWeight.w900, fontSize: size * .38)));
}

class BENDartIcon extends StatelessWidget {
  final bool active;
  const BENDartIcon({super.key, this.active = false});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 22,
        height: 22,
        child: CustomPaint(painter: _BENDartPainter(active: active)),
      );
}

class _BENDartPainter extends CustomPainter {
  final bool active;
  const _BENDartPainter({required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    final color = active ? BenTokens.danger : BenTokens.muted;
    final paint = Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1.7;
    final center = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(center, size.width * .34, paint);
    canvas.drawCircle(center, size.width * .18, paint);
    final dart = Path()..moveTo(size.width * .08, size.height * .80)..lineTo(size.width * .78, size.height * .20);
    canvas.drawPath(dart, paint);
    final tip = Path()..moveTo(size.width * .78, size.height * .20)..lineTo(size.width * .60, size.height * .22)..lineTo(size.width * .76, size.height * .40)..close();
    canvas.drawPath(tip, paint);
  }

  @override
  bool shouldRepaint(covariant _BENDartPainter oldDelegate) => oldDelegate.active != active;
}

class BENFeatherIcon extends StatelessWidget {
  final bool active;
  const BENFeatherIcon({super.key, this.active = false});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 22,
        height: 22,
        child: CustomPaint(
          painter: _BENFeatherPainter(
            color: active
                ? BenTokens.gold
                : Theme.of(context).colorScheme.onSurface.withValues(alpha: .72),
          ),
        ),
      );
}

class _BENFeatherPainter extends CustomPainter {
  final Color color;
  const _BENFeatherPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(size.width * .22, size.height * .82)
      ..cubicTo(size.width * .34, size.height * .58, size.width * .40, size.height * .20, size.width * .76, size.height * .16)
      ..cubicTo(size.width * .86, size.height * .40, size.width * .74, size.height * .70, size.width * .22, size.height * .82)
      ..moveTo(size.width * .27, size.height * .72)
      ..lineTo(size.width * .70, size.height * .28)
      ..moveTo(size.width * .40, size.height * .57)
      ..lineTo(size.width * .58, size.height * .48)
      ..moveTo(size.width * .33, size.height * .67)
      ..lineTo(size.width * .48, size.height * .63);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _BENFeatherPainter oldDelegate) => oldDelegate.color != color;
}

class _MapMemoryButton extends StatelessWidget {
  final VoidCallback? onTap;
  const _MapMemoryButton({required this.onTap});
  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Material(
      color: enabled ? BenTokens.gold.withValues(alpha: .12) : Theme.of(context).colorScheme.onSurface.withValues(alpha: .035),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: 34, height: 34, child: Stack(alignment: Alignment.center, children: [
          Icon(Icons.map_outlined, size: 19, color: enabled ? BenTokens.gold : BenTokens.white.withValues(alpha: .32)),
          Positioned(right: 6, top: 6, child: Container(width: 12, height: 12, padding: const EdgeInsets.all(2), decoration: const BoxDecoration(color: BenTokens.gold, shape: BoxShape.circle), child: Image(image: AssetImage('assets/branding/ben_master_logo.png'), fit: BoxFit.contain))),
        ])),
      ),
    );
  }
}

class _SocialActionButton extends StatelessWidget {
  final Widget icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _SocialActionButton({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 20,
                height: 20,
                child: FittedBox(fit: BoxFit.contain, child: icon),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w900,
                  color: active ? BenTokens.cyan : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData? icon;
  final String label;
  final bool active;
  final Color? activeColor;
  final VoidCallback onTap;
  const _ActionButton({this.icon, required this.label, required this.onTap, this.active = false, this.activeColor});
  @override
  Widget build(BuildContext context) {
    final selectedColor = activeColor ?? BenTokens.gold;
    final color = active
        ? selectedColor
        : BenTokens.white.withValues(alpha: .72);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        splashColor: selectedColor.withValues(alpha: .12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(
            color: active
                ? selectedColor.withValues(alpha: .105)
                : Colors.white.withValues(alpha: .035),
            borderRadius: BorderRadius.circular(99),
            border: Border.all(
              color: active
                  ? selectedColor.withValues(alpha: .34)
                  : Colors.white.withValues(alpha: .075),
              width: .8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class _TextMemoryShareScreen extends StatefulWidget {
  const _TextMemoryShareScreen({required this.memory});

  final Memory memory;

  @override
  State<_TextMemoryShareScreen> createState() => _TextMemoryShareScreenState();
}

class _TextMemoryShareScreenState extends State<_TextMemoryShareScreen> {
  final GlobalKey _cardKey = GlobalKey();
  bool _sharing = false;

  Future<void> _shareImage() async {
    if (_sharing) return;
    setState(() => _sharing = true);

    Directory? tempDirectory;
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundaryContext = _cardKey.currentContext;
      final renderObject = boundaryContext?.findRenderObject();
      if (renderObject is! RenderRepaintBoundary) {
        throw StateError('Paylaşım görseli hazırlanamadı.');
      }

      final image = await renderObject.toImage(pixelRatio: 3);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) {
        throw StateError('Paylaşım görseli oluşturulamadı.');
      }

      tempDirectory = await Directory.systemTemp.createTemp('ben-yazi-share-');
      final imageFile = File(
        '${tempDirectory.path}/ben-yazi-${DateTime.now().millisecondsSinceEpoch}.png',
      );
      await imageFile.writeAsBytes(
        byteData.buffer.asUint8List(),
        flush: true,
      );

      final title = widget.memory.title?.trim();
      final body = (widget.memory.text ?? '').trim();
      final caption = title?.isNotEmpty == true ? title! : body;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(imageFile.path, mimeType: 'image/png')],
          text: 'BEN’de bir yazı: $caption',
          subject: 'BEN · Yazı',
        ),
      );

      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(() => _sharing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error.toString().replaceFirst('StateError: ', ''),
            ),
          ),
        );
      }
    } finally {
      if (tempDirectory != null && await tempDirectory.exists()) {
        await tempDirectory.delete(recursive: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF091216),
      appBar: AppBar(
        backgroundColor: const Color(0xFF091216),
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Paylaşım önizlemesi',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
        child: Center(
          child: RepaintBoundary(
            key: _cardKey,
            child: SizedBox(
              width: 360,
              child: Material(
                color: Colors.transparent,
                child: BENTextShareCard(memory: widget.memory),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(18, 8, 18, 14),
        child: FilledButton.icon(
          onPressed: _sharing ? null : _shareImage,
          icon: _sharing
              ? const SizedBox(
                  width: 17,
                  height: 17,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.ios_share_rounded),
          label: Text(_sharing ? 'Hazırlanıyor…' : 'BEN logolu görseli paylaş'),
          style: FilledButton.styleFrom(
            backgroundColor: BenTokens.cyan,
            foregroundColor: BenTokens.ink,
            padding: const EdgeInsets.symmetric(vertical: 15),
          ),
        ),
      ),
    );
  }
}
