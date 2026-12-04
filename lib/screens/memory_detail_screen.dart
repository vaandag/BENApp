import 'package:flutter/material.dart';

import '../models/memory.dart';
import 'memory_fullscreen_viewer.dart';

/// Compatibility route for older callers; all memory actions use one viewer.
class MemoryDetailScreen extends StatelessWidget {
  final Memory memory;
  final Future<bool> Function(Memory memory)? onDelete;
  final Future<void> Function()? onRefresh;

  const MemoryDetailScreen({
    super.key,
    required this.memory,
    this.onDelete,
    this.onRefresh,
  });

  @override
  Widget build(BuildContext context) => MemoryFullscreenViewer(
        memory: memory,
        memories: [memory],
        onDelete: onDelete,
        onRefresh: onRefresh,
      );
}
