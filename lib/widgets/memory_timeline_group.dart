import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import '../features/media/domain/media_repository_contract.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../models/memory.dart';
import '../screens/memory_detail_screen.dart';
import 'ben_surface.dart';

class MemoryTimelineGroup extends StatelessWidget {
  final DateTime date;
  final List<Memory> memories;
  final MediaRepositoryContract mediaRepository;
  final SocialRepositoryContract socialRepository;
  final MemoryRepositoryContract memoryRepository;
  final ConnectRepositoryContract connectRepository;
  final TrustRepositoryContract trustRepository;

  const MemoryTimelineGroup({
    super.key,
    required this.date,
    required this.memories,
    required this.mediaRepository,
    required this.socialRepository,
    required this.memoryRepository,
    required this.connectRepository,
    required this.trustRepository,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: BenTokens.space1,
            bottom: BenTokens.space3,
          ),
          child: Text(
            _dateTitle(date),
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
          ),
        ),
        ...memories.map(
          (memory) => Padding(
            padding: const EdgeInsets.only(bottom: BenTokens.space3),
            child: _TimelineMemoryCard(
              memory: memory,
              mediaRepository: mediaRepository,
              socialRepository: socialRepository,
              memoryRepository: memoryRepository,
              connectRepository: connectRepository,
              trustRepository: trustRepository,
            ),
          ),
        ),
        const SizedBox(height: BenTokens.space2),
      ],
    );
  }

  String _dateTitle(DateTime date) {
    const months = [
      'Ocak',
      'Şubat',
      'Mart',
      'Nisan',
      'Mayıs',
      'Haziran',
      'Temmuz',
      'Ağustos',
      'Eylül',
      'Ekim',
      'Kasım',
      'Aralık',
    ];

    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }
}

class _TimelineMemoryCard extends StatelessWidget {
  final Memory memory;
  final MediaRepositoryContract mediaRepository;
  final SocialRepositoryContract socialRepository;
  final MemoryRepositoryContract memoryRepository;
  final ConnectRepositoryContract connectRepository;
  final TrustRepositoryContract trustRepository;

  const _TimelineMemoryCard({
    required this.memory,
    required this.mediaRepository,
    required this.socialRepository,
    required this.memoryRepository,
    required this.connectRepository,
    required this.trustRepository,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(BenTokens.radiusLg),
      child: InkWell(
        borderRadius: BorderRadius.circular(BenTokens.radiusLg),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => MemoryDetailScreen(
                memory: memory,
                socialRepository: socialRepository,
                mediaRepository: mediaRepository,
                memoryRepository: memoryRepository,
                connectRepository: connectRepository,
                trustRepository: trustRepository,
              ),
            ),
          );
        },
        child: BenSurface(
          padding: const EdgeInsets.all(BenTokens.space3),
          radius: const BorderRadius.all(
            Radius.circular(BenTokens.radiusLg),
          ),
          child: Row(
            children: [
              _preview(),
              const SizedBox(width: BenTokens.space3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      memory.title ?? _typeTitle(memory.type),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: BenTokens.space1),
                    Text(
                      '${memory.createdAt.hour.toString().padLeft(2, '0')}:'
                      '${memory.createdAt.minute.toString().padLeft(2, '0')}',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: BenTokens.muted,
                          ),
                    ),
                    if (memory.hasText) ...[
                      const SizedBox(height: BenTokens.space2),
                      Text(
                        memory.text!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              height: 1.35,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
              if (memory.isPinned)
                const Padding(
                  padding: EdgeInsets.only(left: BenTokens.space2),
                  child: Icon(
                    Icons.push_pin_rounded,
                    size: 18,
                    color: BenTokens.gold,
                  ),
                ),
              if (memory.isFavorite)
                const Padding(
                  padding: EdgeInsets.only(left: BenTokens.space2),
                  child: Icon(
                    Icons.favorite_rounded,
                    size: 18,
                    color: BenTokens.danger,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _preview() {
    if (memory.hasPhoto) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(BenTokens.radiusSm),
        child: Image.file(
          memory.photo!,
          width: 74,
          height: 74,
          fit: BoxFit.cover,
        ),
      );
    }

    final icon = switch (memory.type) {
      MemoryType.photo => Icons.photo_outlined,
      MemoryType.video => Icons.videocam_outlined,
      MemoryType.text => Icons.edit_outlined,
      MemoryType.music => Icons.music_note_outlined,
      MemoryType.location => Icons.location_on_outlined,
    };

    return Container(
      width: 74,
      height: 74,
      decoration: BoxDecoration(
        color: BenTokens.panel2,
        borderRadius: BorderRadius.circular(BenTokens.radiusSm),
        border: Border.all(
          color: BenTokens.cyan.withValues(alpha: .18),
        ),
      ),
      child: Icon(
        icon,
        size: 30,
        color: BenTokens.cyanBright,
      ),
    );
  }

  String _typeTitle(MemoryType type) {
    return switch (type) {
      MemoryType.photo => 'Fotoğraf anısı',
      MemoryType.video => 'Video anısı',
      MemoryType.text => 'Yazı anısı',
      MemoryType.music => 'Müzik anısı',
      MemoryType.location => 'Konum anısı',
    };
  }
}
