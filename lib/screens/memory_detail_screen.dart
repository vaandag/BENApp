import 'package:flutter/material.dart';

import '../models/memory.dart';
import '../features/media/domain/media_repository_contract.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import 'memory_fullscreen_viewer.dart';

/// Compatibility route for older callers; all memory actions use one viewer.
class MemoryDetailScreen extends StatelessWidget {
  final Memory memory;
  final Future<bool> Function(Memory memory)? onDelete;
  final Future<void> Function()? onRefresh;
  final SocialRepositoryContract socialRepository;
  final MediaRepositoryContract mediaRepository;
  final MemoryRepositoryContract memoryRepository;
  final ConnectRepositoryContract connectRepository;
  final TrustRepositoryContract trustRepository;

  const MemoryDetailScreen({
    super.key,
    required this.memory,
    this.onDelete,
    this.onRefresh,
    required this.socialRepository,
    required this.mediaRepository,
    required this.memoryRepository,
    required this.connectRepository,
    required this.trustRepository,
  });

  @override
  Widget build(BuildContext context) => MemoryFullscreenViewer(
        memory: memory,
        memories: [memory],
        onDelete: onDelete,
        onRefresh: onRefresh,
        socialRepository: socialRepository,
        mediaRepository: mediaRepository,
        memoryRepository: memoryRepository,
        connectRepository: connectRepository,
        trustRepository: trustRepository,
      );
}
