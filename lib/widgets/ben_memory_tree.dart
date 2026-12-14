import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import '../features/media/domain/media_repository_contract.dart';
import '../features/memories/domain/memory_tree_projection.dart';
import '../features/progression/domain/progression_preview.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../models/memory.dart';
import 'ben_cosmic_backdrop.dart';

class BenMemoryTreeSection extends StatefulWidget {
  const BenMemoryTreeSection({
    super.key,
    required this.memories,
    required this.mediaRepository,
    required this.onOpenMemory,
    required this.onOpenMap,
    required this.progressionRepository,
  });

  final List<Memory> memories;
  final MediaRepositoryContract mediaRepository;
  final ValueChanged<Memory> onOpenMemory;
  final VoidCallback onOpenMap;
  final SocialRepositoryContract progressionRepository;

  @override
  State<BenMemoryTreeSection> createState() => _BenMemoryTreeSectionState();
}

class _BenMemoryTreeSectionState extends State<BenMemoryTreeSection> {
  ProgressionPreview? _progression;
  bool _progressionLoading = true;

  @override
  void initState() {
    super.initState();
    _loadProgression();
  }

  Future<void> _loadProgression() async {
    try {
      final payload = await widget.progressionRepository.getProgression();
      if (!mounted) return;
      setState(() {
        _progression = ProgressionPreview.fromJson(payload);
        _progressionLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _progressionLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tree = MemoryTreeProjection.fromMemories(widget.memories);
    final latest = tree.memories.take(5).toList(growable: false);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF17343A), BenTokens.panel, BenTokens.night2],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: BenTokens.gold.withValues(alpha: .22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: BenTokens.gold.withValues(alpha: .12),
                  border: Border.all(
                    color: BenTokens.gold.withValues(alpha: .45),
                  ),
                ),
                child: const Icon(
                  Icons.park_rounded,
                  color: BenTokens.gold,
                  size: 19,
                ),
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ANI AĞACIM',
                      style: TextStyle(
                        color: BenTokens.gold,
                        fontSize: 10,
                        letterSpacing: 1.1,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 3),
                    Text(
                      'Kalıcı anılarından büyüyen dünya',
                      style: TextStyle(
                        color: BenTokens.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: tree.memories.isEmpty
                    ? null
                    : () => _openTree(context, tree),
                child: const Text('Ağacı aç'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _MemoryTreeCanopy(
            memoryCount: tree.memories.length,
            locatedCount: tree.locatedCount,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _TreeMetric(
                value: tree.memories.length.toString(),
                label: 'KALICI ANI',
              ),
              const SizedBox(width: 8),
              _TreeMetric(value: tree.yearCount.toString(), label: 'YIL'),
              const SizedBox(width: 8),
              _TreeMetric(
                value: tree.locatedCount.toString(),
                label: 'HARİTA İZİ',
              ),
            ],
          ),
          const SizedBox(height: 12),
          _TreeBadgeMilestones(
            progression: _progression,
            loading: _progressionLoading,
          ),
          const SizedBox(height: 12),
          if (latest.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              decoration: BoxDecoration(
                color: BenTokens.ink.withValues(alpha: .28),
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Row(
                children: [
                  Icon(Icons.spa_outlined, color: BenTokens.gold, size: 20),
                  SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'İlk kalıcı anını paylaştığında ağacının ilk dalı burada büyüyecek.',
                      style: TextStyle(
                        color: BenTokens.muted,
                        fontSize: 11,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'SON EKLENEN YAPRAKLAR',
                    style: TextStyle(
                      color: BenTokens.cyanSoft,
                      fontSize: 9,
                      letterSpacing: .8,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                Text(
                  '${tree.yearCount} zaman dalı',
                  style: const TextStyle(
                    color: BenTokens.muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: latest.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final memory = latest[index];
                  return _TreePreviewLeaf(
                    memory: memory,
                    mediaRepository: widget.mediaRepository,
                    onTap: () => widget.onOpenMemory(memory),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              if (tree.locatedCount > 0)
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: widget.onOpenMap,
                    icon: const Icon(Icons.public_rounded, size: 15),
                    label: const Text('Haritadaki izler'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: BenTokens.cyan,
                      side: BorderSide(
                        color: BenTokens.cyan.withValues(alpha: .32),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      textStyle: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              if (tree.locatedCount > 0) const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  onPressed: tree.memories.isEmpty
                      ? null
                      : () => _openTree(context, tree),
                  icon: const Icon(Icons.account_tree_rounded, size: 15),
                  label: const Text('Zaman dallarını gör'),
                  style: FilledButton.styleFrom(
                    backgroundColor: BenTokens.gold.withValues(alpha: .16),
                    foregroundColor: BenTokens.gold,
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    textStyle: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _openTree(BuildContext context, MemoryTreeProjection tree) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BenMemoryTreeScreen(
          tree: tree,
          mediaRepository: widget.mediaRepository,
          onOpenMemory: widget.onOpenMemory,
          onOpenMap: widget.onOpenMap,
          progression: _progression,
        ),
      ),
    );
  }
}

class BenMemoryTreeScreen extends StatelessWidget {
  const BenMemoryTreeScreen({
    super.key,
    required this.tree,
    required this.mediaRepository,
    required this.onOpenMemory,
    required this.onOpenMap,
    this.progression,
  });

  final MemoryTreeProjection tree;
  final MediaRepositoryContract mediaRepository;
  final ValueChanged<Memory> onOpenMemory;
  final VoidCallback onOpenMap;
  final ProgressionPreview? progression;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BenTokens.night,
      body: Stack(
        children: [
          const Positioned.fill(child: BenCosmicBackdrop(dark: true)),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 7, 16, 12),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Geri',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: BenTokens.white,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ANI AĞACIM',
                              style: TextStyle(
                                color: BenTokens.gold,
                                fontSize: 10,
                                letterSpacing: 1.2,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'Zaman içinde bıraktığın izler',
                              style: TextStyle(
                                color: BenTokens.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (tree.locatedCount > 0)
                        IconButton(
                          tooltip: 'Konumlu anıları haritada gör',
                          onPressed: () {
                            Navigator.of(context).pop();
                            onOpenMap();
                          },
                          icon: const Icon(
                            Icons.public_rounded,
                            color: BenTokens.cyan,
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 30),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _TreeOverview(tree: tree, progression: progression),
                        const SizedBox(height: 17),
                        if (tree.years.isEmpty)
                          const _TreeEmptyState()
                        else
                          for (final year in tree.years) ...[
                            _TreeYearBranchCard(
                              year: year,
                              mediaRepository: mediaRepository,
                              onOpenMemory: onOpenMemory,
                            ),
                            const SizedBox(height: 14),
                          ],
                        const SizedBox(height: 8),
                        const Center(
                          child: Text(
                            'Her kalıcı anı, BEN dünyanda yeni bir iz bırakır.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: BenTokens.muted,
                              fontSize: 10,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


class _TreeBadgeMilestones extends StatelessWidget {
  const _TreeBadgeMilestones({
    required this.progression,
    this.loading = false,
  });

  final ProgressionPreview? progression;
  final bool loading;

  static const _treeBadgeIds = <String>{
    'first_memory',
    'memory_10',
    'memory_50',
    'time_keeper',
    'world_mapper',
  };

  IconData _icon(String id) => switch (id) {
    'first_memory' => Icons.flag_rounded,
    'memory_10' => Icons.collections_bookmark_rounded,
    'memory_50' => Icons.auto_awesome_rounded,
    'time_keeper' => Icons.history_rounded,
    'world_mapper' => Icons.public_rounded,
    _ => Icons.workspace_premium_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final badges = progression?.badges
        .where((badge) => _treeBadgeIds.contains(badge.id))
        .toList(growable: false) ?? const <ProgressionBadgePreview>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'AĞACININ ROZET YOLU',
                style: TextStyle(
                  color: BenTokens.gold,
                  fontSize: 9,
                  letterSpacing: .8,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            if (progression != null)
              Text(
                '${progression!.earnedBadges}/${progression!.totalBadges} kazanıldı',
                style: const TextStyle(
                  color: BenTokens.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: LinearProgressIndicator(minHeight: 3),
          )
        else if (badges.isEmpty)
          const Text(
            'Rozet ilerlemesi şu an görüntülenemiyor.',
            style: TextStyle(color: BenTokens.muted, fontSize: 10),
          )
        else
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: badges.length,
              separatorBuilder: (_, __) => const SizedBox(width: 7),
              itemBuilder: (context, index) {
                final badge = badges[index];
                final color = badge.earned ? BenTokens.gold : BenTokens.cyan;
                final current = badge.target > 0
                    ? badge.current.clamp(0, badge.target)
                    : badge.current;
                final targetLabel = badge.target > 0
                    ? '${current}/${badge.target}'
                    : badge.earned ? 'Kazanıldı' : 'Devam ediyor';
                return Container(
                  width: 142,
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: BenTokens.ink.withValues(alpha: .24),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: color.withValues(alpha: .23)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(_icon(badge.id), color: color, size: 15),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              badge.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: BenTokens.white,
                                fontSize: 9,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          if (badge.earned)
                            Icon(Icons.check_circle_rounded,color:color,size:12),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        targetLabel,
                        style: TextStyle(
                          color: color,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(99),
                        child: LinearProgressIndicator(
                          value: badge.progress,
                          minHeight: 4,
                          backgroundColor: Colors.white.withValues(alpha: .09),
                          valueColor: AlwaysStoppedAnimation<Color>(color),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _TreeOverview extends StatelessWidget {
  const _TreeOverview({required this.tree, this.progression});

  final MemoryTreeProjection tree;
  final ProgressionPreview? progression;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF24433F), BenTokens.panel2, BenTokens.night2],
        ),
        border: Border.all(color: BenTokens.gold.withValues(alpha: .28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.park_rounded, color: BenTokens.gold, size: 24),
              SizedBox(width: 9),
              Expanded(
                child: Text(
                  'Köklerin anıların, dalların zaman.',
                  style: TextStyle(
                    color: BenTokens.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _TreeMetric(
                value: tree.memories.length.toString(),
                label: 'KALICI ANI',
              ),
              const SizedBox(width: 8),
              _TreeMetric(value: tree.yearCount.toString(), label: 'YIL'),
              const SizedBox(width: 8),
              _TreeMetric(
                value: tree.locatedCount.toString(),
                label: 'KONUM',
              ),
            ],
          ),
          const SizedBox(height: 12),
          _TreeBadgeMilestones(progression: progression, loading: false),
          const SizedBox(height: 11),
          const Text(
            'Story paylaşımların ayrı arşivinde kalır. Burada yalnızca kalıcı anıların, oluşturuldukları yıl ve ay sırasıyla yer alır.',
            style: TextStyle(
              color: BenTokens.muted,
              fontSize: 10,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _TreeYearBranchCard extends StatelessWidget {
  const _TreeYearBranchCard({
    required this.year,
    required this.mediaRepository,
    required this.onOpenMemory,
  });

  final MemoryTreeYearBranch year;
  final MediaRepositoryContract mediaRepository;
  final ValueChanged<Memory> onOpenMemory;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: BenTokens.gold.withValues(alpha: .14),
                border: Border.all(color: BenTokens.gold.withValues(alpha: .7)),
              ),
              child: const Icon(
                Icons.nature_rounded,
                color: BenTokens.gold,
                size: 18,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: BenTokens.panel,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: BenTokens.gold.withValues(alpha: .25),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      year.year.toString(),
                      style: const TextStyle(
                        color: BenTokens.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${year.memoryCount} kalıcı anı • ${year.months.length} dal',
                      style: const TextStyle(
                        color: BenTokens.muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Container(
            width: 2,
            height: 14,
            color: BenTokens.gold.withValues(alpha: .5),
          ),
        ),
        Container(
          margin: const EdgeInsets.only(left: 8),
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 5),
          decoration: BoxDecoration(
            color: BenTokens.panel.withValues(alpha: .76),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: BenTokens.line.withValues(alpha: .7)),
          ),
          child: Column(
            children: [
              for (var index = 0; index < year.months.length; index++) ...[
                _TreeMonthBranch(
                  month: year.months[index],
                  mediaRepository: mediaRepository,
                  onOpenMemory: onOpenMemory,
                ),
                if (index != year.months.length - 1)
                  const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TreeMonthBranch extends StatelessWidget {
  const _TreeMonthBranch({
    required this.month,
    required this.mediaRepository,
    required this.onOpenMemory,
  });

  final MemoryTreeMonthBranch month;
  final MediaRepositoryContract mediaRepository;
  final ValueChanged<Memory> onOpenMemory;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: BenTokens.cyan,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _treeMonthName(month.month),
              style: const TextStyle(
                color: BenTokens.cyanSoft,
                fontSize: 11,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 7),
            Text(
              '${month.memoryCount} yaprak',
              style: const TextStyle(
                color: BenTokens.muted,
                fontSize: 9,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final memory in month.memories)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 7),
            child: Row(
              children: [
                Container(
                  width: 13,
                  height: 2,
                  color: BenTokens.cyan.withValues(alpha: .55),
                ),
                Expanded(
                  child: _TreeMemoryNode(
                    memory: memory,
                    mediaRepository: mediaRepository,
                    onTap: () => onOpenMemory(memory),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _TreeMemoryNode extends StatelessWidget {
  const _TreeMemoryNode({
    required this.memory,
    required this.mediaRepository,
    required this.onTap,
  });

  final Memory memory;
  final MediaRepositoryContract mediaRepository;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = memory.title?.trim().isNotEmpty == true
        ? memory.title!.trim()
        : memory.hasText
            ? memory.text!.trim().replaceAll('\n', ' ')
            : switch (memory.type) {
                MemoryType.photo => 'Fotoğraf anısı',
                MemoryType.video => 'Video anısı',
                MemoryType.text => 'Yazılı anı',
                MemoryType.music => 'Müzik anısı',
                MemoryType.location => 'Konum anısı',
              };
    final subtitle = memory.hasLocation
        ? 'Haritada bir iz bıraktın'
        : memory.hasDescription
            ? memory.description!.trim()
            : _treeDate(memory.createdAt);

    return Material(
      color: BenTokens.night2,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: BenTokens.cyan.withValues(alpha: .14),
            ),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 52,
                height: 52,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: _TreeMemoryCover(
                    memory: memory,
                    mediaRepository: mediaRepository,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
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
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: BenTokens.muted,
                        fontSize: 9,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Icon(
                          memory.hasLocation
                              ? Icons.location_on_rounded
                              : Icons.eco_rounded,
                          size: 11,
                          color: memory.hasLocation
                              ? BenTokens.cyan
                              : BenTokens.gold,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _treeDate(memory.createdAt),
                          style: const TextStyle(
                            color: BenTokens.muted,
                            fontSize: 8,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: BenTokens.cyanSoft,
                size: 18,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TreeMemoryCover extends StatelessWidget {
  const _TreeMemoryCover({
    required this.memory,
    required this.mediaRepository,
  });

  final Memory memory;
  final MediaRepositoryContract mediaRepository;

  @override
  Widget build(BuildContext context) {
    final photo = memory.photo;
    if (memory.type == MemoryType.photo &&
        photo != null &&
        photo.existsSync()) {
      return Image.file(
        photo,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _fallback(),
      );
    }

    final mediaUrl = memory.mediaUrl?.trim() ?? '';
    if (memory.type == MemoryType.photo && mediaUrl.isNotEmpty) {
      try {
        final request = mediaRepository.resolveProtectedMedia(mediaUrl);
        return Image.network(
          request.uri.toString(),
          headers: request.headers,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => _fallback(),
        );
      } catch (_) {
        return _fallback();
      }
    }

    return _fallback();
  }

  Widget _fallback() {
    final icon = switch (memory.type) {
      MemoryType.photo => Icons.photo_rounded,
      MemoryType.video => Icons.play_circle_fill_rounded,
      MemoryType.text => Icons.article_rounded,
      MemoryType.music => Icons.music_note_rounded,
      MemoryType.location => Icons.place_rounded,
    };
    return Container(
      color: BenTokens.panel2,
      alignment: Alignment.center,
      child: Icon(icon, color: BenTokens.cyan, size: 22),
    );
  }
}

class _TreePreviewLeaf extends StatelessWidget {
  const _TreePreviewLeaf({
    required this.memory,
    required this.mediaRepository,
    required this.onTap,
  });

  final Memory memory;
  final MediaRepositoryContract mediaRepository;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = memory.title?.trim().isNotEmpty == true
        ? memory.title!.trim()
        : memory.hasText
            ? memory.text!.trim().replaceAll('\n', ' ')
            : _treeDate(memory.createdAt);

    return SizedBox(
      width: 116,
      child: Material(
        color: BenTokens.ink.withValues(alpha: .28),
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: BenTokens.gold.withValues(alpha: .18),
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 42,
                  height: 68,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: _TreeMemoryCover(
                      memory: memory,
                      mediaRepository: mediaRepository,
                    ),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: BenTokens.white,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TreeMetric extends StatelessWidget {
  const _TreeMetric({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
        decoration: BoxDecoration(
          color: BenTokens.ink.withValues(alpha: .25),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: BenTokens.line.withValues(alpha: .8)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: const TextStyle(
                color: BenTokens.white,
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: BenTokens.muted,
                fontSize: 7.5,
                fontWeight: FontWeight.w900,
                letterSpacing: .35,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MemoryTreeCanopy extends StatelessWidget {
  const _MemoryTreeCanopy({
    required this.memoryCount,
    required this.locatedCount,
  });

  final int memoryCount;
  final int locatedCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 102,
      padding: const EdgeInsets.fromLTRB(14, 10, 9, 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFF10232B), Color(0xFF142B31), Color(0xFF102029)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: BenTokens.gold.withValues(alpha: .18)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ZAMANLA BÜYÜYEN BİR AĞ',
                  style: TextStyle(
                    color: BenTokens.gold,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  memoryCount == 0
                      ? 'İlk anın için yer hazır.'
                      : '$memoryCount anı, tek bir yaşam ağacında.',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: BenTokens.white,
                    fontSize: 13,
                    height: 1.25,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  locatedCount == 0
                      ? 'Anıların zamanla dallanır.'
                      : '$locatedCount anı dünyanda bir konuma bağlı.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: BenTokens.muted,
                    fontSize: 9,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          ExcludeSemantics(
            child: CustomPaint(
              size: const Size(104, 82),
              painter: _MemoryTreeCanopyPainter(
                memoryCount: memoryCount,
                locatedCount: locatedCount,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MemoryTreeCanopyPainter extends CustomPainter {
  const _MemoryTreeCanopyPainter({
    required this.memoryCount,
    required this.locatedCount,
  });

  final int memoryCount;
  final int locatedCount;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width;
    final sy = size.height;
    Offset point(double x, double y) => Offset(sx * x, sy * y);

    final glowPaint = Paint()
      ..color = BenTokens.gold.withValues(alpha: .10)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    canvas.drawCircle(point(.51, .49), size.height * .34, glowPaint);

    final trunkPaint = Paint()
      ..color = const Color(0xFFC9A65C).withValues(alpha: .92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final trunk = Path()
      ..moveTo(sx * .50, sy * .98)
      ..cubicTo(sx * .46, sy * .76, sx * .57, sy * .55, sx * .51, sy * .17);
    canvas.drawPath(trunk, trunkPaint);

    final branches = <(Offset, Offset, Offset)>[
      (point(.49, .76), point(.34, .61), point(.17, .52)),
      (point(.49, .62), point(.33, .44), point(.20, .31)),
      (point(.50, .48), point(.42, .32), point(.39, .17)),
      (point(.52, .73), point(.68, .58), point(.84, .50)),
      (point(.52, .57), point(.68, .42), point(.81, .30)),
      (point(.52, .43), point(.59, .29), point(.64, .15)),
      (point(.48, .86), point(.33, .83), point(.22, .77)),
      (point(.53, .85), point(.69, .82), point(.82, .73)),
    ];

    final branchPaint = Paint()
      ..color = const Color(0xFFB89550).withValues(alpha: .74)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.65
      ..strokeCap = StrokeCap.round;
    for (final branch in branches) {
      final path = Path()
        ..moveTo(branch.$1.dx, branch.$1.dy)
        ..quadraticBezierTo(
          branch.$2.dx,
          branch.$2.dy,
          branch.$3.dx,
          branch.$3.dy,
        );
      canvas.drawPath(path, branchPaint);
    }

    final endpoints = branches.map((branch) => branch.$3).toList();
    final activeLeaves = memoryCount == 0
        ? 2
        : (4 + memoryCount).clamp(4, endpoints.length * 2);
    final leafPaint = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < activeLeaves; i++) {
      final endpoint = endpoints[i % endpoints.length];
      final offset = i < endpoints.length
          ? endpoint
          : Offset(
              endpoint.dx + (i.isEven ? -sx * .035 : sx * .035),
              endpoint.dy + sy * .045,
            );
      final isLocated = locatedCount > 0 && i < (locatedCount.clamp(1, 5));
      leafPaint.color = isLocated
          ? BenTokens.cyan.withValues(alpha: .92)
          : BenTokens.gold.withValues(alpha: .92);
      canvas.drawCircle(offset, i < endpoints.length ? 3.2 : 2.3, leafPaint);
    }

    final rootPaint = Paint()
      ..color = const Color(0xFFC9A65C).withValues(alpha: .6)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(point(.50, .96), point(.35, .99), rootPaint);
    canvas.drawLine(point(.50, .96), point(.66, .99), rootPaint);
    canvas.drawCircle(
      point(.50, .98),
      2.7,
      Paint()..color = BenTokens.gold,
    );
  }

  @override
  bool shouldRepaint(covariant _MemoryTreeCanopyPainter oldDelegate) =>
      oldDelegate.memoryCount != memoryCount ||
      oldDelegate.locatedCount != locatedCount;
}

class _TreeEmptyState extends StatelessWidget {
  const _TreeEmptyState();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: BenTokens.gold.withValues(alpha: .18)),
      ),
      child: const Column(
        children: [
          Icon(Icons.park_outlined, color: BenTokens.gold, size: 38),
          SizedBox(height: 10),
          Text(
            'Ağacın ilk anını bekliyor',
            style: TextStyle(
              color: BenTokens.white,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          SizedBox(height: 5),
          Text(
            'Kalıcı bir anı paylaştığında kökün oluşacak. Story paylaşımların ayrı arşivinde kalır.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: BenTokens.muted,
              fontSize: 11,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

String _treeMonthName(int month) {
  const months = [
    'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran',
    'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık',
  ];
  if (month < 1 || month > 12) return 'Bilinmeyen ay';
  return months[month - 1];
}

String _treeDate(DateTime date) {
  final day = date.day.toString().padLeft(2, '0');
  final month = date.month.toString().padLeft(2, '0');
  return '${day}.${month}.${date.year}';
}
