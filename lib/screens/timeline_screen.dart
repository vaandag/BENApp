import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';

import '../widgets/ben_secondary_bottom_nav.dart';
import '../models/memory.dart';
import '../widgets/memory_timeline_group.dart';
import '../features/media/domain/media_repository_contract.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';

class TimelineScreen
    extends StatelessWidget {
  final List<Memory> memories;
  final MediaRepositoryContract mediaRepository;
  final SocialRepositoryContract socialRepository;
  final MemoryRepositoryContract memoryRepository;
  final ConnectRepositoryContract connectRepository;
  final TrustRepositoryContract trustRepository;

  const TimelineScreen({
    super.key,
    required this.memories,
    required this.mediaRepository,
    required this.socialRepository,
    required this.memoryRepository,
    required this.connectRepository,
    required this.trustRepository,
  });

  @override
  Widget build(BuildContext context) {
    final groups =
        _groupByDate(memories);

    return BENPageScaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
      backgroundColor:
          const Color(0xFFFAFAF8),
      appBar: BENAppBar(
        backgroundColor:
            const Color(0xFFFAFAF8),
        surfaceTintColor:
            Colors.transparent,
        elevation: 0,
        title: const Text(
          'Zaman Çizelgesi',
          style: TextStyle(
            fontWeight:
                FontWeight.w800,
          ),
        ),
      ),
      body: groups.isEmpty
          ? const Center(
              child: Text(
                'Henüz zaman çizelgende anı yok.',
                style: TextStyle(
                  fontWeight:
                      FontWeight.w600,
                ),
              ),
            )
          : ListView.builder(
              padding:
                  const EdgeInsets
                      .fromLTRB(
                16,
                12,
                16,
                40,
              ),
              itemCount:
                  groups.length,
              itemBuilder:
                  (context, index) {
                final entry =
                    groups.entries
                        .elementAt(
                  index,
                );

                return MemoryTimelineGroup(
                  date: entry.key,
                  memories: entry.value,
                  mediaRepository: mediaRepository,
                  socialRepository: socialRepository,
                  memoryRepository: memoryRepository,
                  connectRepository: connectRepository,
                  trustRepository: trustRepository,
                );
              },
            ),
    );
  }

  Map<DateTime, List<Memory>>
      _groupByDate(
    List<Memory> memories,
  ) {
    final sorted = [...memories]
      ..sort(
        (a, b) =>
            b.createdAt.compareTo(
          a.createdAt,
        ),
      );

    final groups =
        <DateTime, List<Memory>>{};

    for (final memory in sorted) {
      final date = DateTime(
        memory.createdAt.year,
        memory.createdAt.month,
        memory.createdAt.day,
      );

      groups
          .putIfAbsent(
            date,
            () => [],
          )
          .add(memory);
    }

    return groups;
  }
}