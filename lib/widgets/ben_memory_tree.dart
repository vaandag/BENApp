import 'dart:io';

import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import '../features/media/domain/media_repository_contract.dart';
import '../features/memories/domain/memory_tree_projection.dart';
import '../models/memory.dart';
import 'ben_cosmic_backdrop.dart';

class BenMemoryTreeSection extends StatelessWidget {
  const BenMemoryTreeSection({
    super.key,
    required this.memories,
    required this.mediaRepository,
    required this.onOpenMemory,
    required this.onOpenMap,
  });

  final List<Memory> memories;
  final MediaRepositoryContract mediaRepository;
  final ValueChanged<Memory> onOpenMemory;
  final VoidCallback onOpenMap;

  @override
  Widget build(BuildContext context) {
    final tree = MemoryTreeProjection.fromMemories(memories);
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
          const SizedBox(height: 13),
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
                  tree.yearCount.toString() + ' zaman dalı',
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
                    mediaRepository: mediaRepository,
                    onTap: () => onOpenMemory(memory),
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
                    onPressed: onOpenMap,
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
          mediaRepository: mediaRepository,
          onOpenMemory: onOpenMemory,
          onOpenMap: onOpenMap,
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
  });

  final MemoryTreeProjection tree;
  final MediaRepositoryContract mediaRepository;
  final ValueChanged<Memory> onOpenMemory;
  final VoidCallback onOpenMap;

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
                        _TreeOverview(tree: tree),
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

class _TreeOverview extends StatelessWidget {
  const _TreeOverview({required this.tree});

  final MemoryTreeProjection tree;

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
                      year.memoryCount.toString() +
                          ' kalıcı anı • ' +
                          year.months.length.toString() +
                          ' dal',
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
              month.memoryCount.toString() + ' yaprak',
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
  return day + '.' + month + '.' + date.year.toString();
}
