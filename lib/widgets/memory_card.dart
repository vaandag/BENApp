import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../models/memory.dart';
import '../core/theme/app_tokens.dart';
import '../features/memories/domain/text_card_style.dart';

class MemoryCard extends StatelessWidget {
  final Memory memory;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  const MemoryCard({
    super.key,
    required this.memory,
    this.onTap,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF24111D), Color(0xFF17101F), Color(0xFF0B0710)],
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: BenTokens.cyan.withValues(alpha: .18)),
            boxShadow: [
              BoxShadow(color: BenTokens.red.withValues(alpha: .10), blurRadius: 20, offset: const Offset(-4, 6)),
              BoxShadow(color: BenTokens.cyan.withValues(alpha: .08), blurRadius: 18, offset: const Offset(4, -3)),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment:
                CrossAxisAlignment.start,
            children: [
              _buildPreview(context),
              _buildFooter(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        14,
        12,
        7,
        13,
      ),
      child: Row(
        children: [
          _TypeIcon(
            type: memory.type,
          ),

          const SizedBox(width: 10),

          Expanded(
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Text(
                  _typeTitle(memory.type),
                  maxLines: 1,
                  overflow:
                      TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface,
                  ),
                ),

                const SizedBox(height: 2),

                Text(
                  _formatDate(
                    memory.createdAt,
                  ),
                  style: TextStyle(
                    fontSize: 11,
                    color:
                        theme.colorScheme.onSurface.withValues(alpha: .52),
                  ),
                ),
              ],
            ),
          ),

          PopupMenuButton<String>(
            padding: EdgeInsets.zero,
            constraints:
                const BoxConstraints(
              minWidth: 42,
              minHeight: 42,
            ),
            icon: Icon(
              Icons.more_horiz_rounded,
              color:
                  theme.colorScheme.onSurface.withValues(alpha: .52),
              size: 21,
            ),
            onSelected: (value) {
              if (value == 'delete') {
                onDelete?.call();
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem<String>(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(
                      Icons
                          .delete_outline_rounded,
                      color: Colors.red,
                    ),
                    SizedBox(width: 10),
                    Text('Sil'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPreview(BuildContext context) {
    if (memory.hasPhoto) {
      return AspectRatio(
        aspectRatio: 1.08,
        child: Image.file(
          memory.photo!,
          width: double.infinity,
          fit: BoxFit.cover,
          cacheWidth: 900,
          errorBuilder:
              (_, _, _) {
            return const _ErrorPreview(
              icon:
                  Icons.broken_image_outlined,
            );
          },
        ),
      );
    }

    if (memory.hasVideo) {
      return _VideoPreview(
        videoPath: memory.video!,
      );
    }

    if (memory.hasMusic) return _MusicMemoryPreview(memory: memory);

    if (memory.hasText) {
      return _TextMemoryPreview(memory: memory);
    }

    if (memory.type ==
        MemoryType.location) {
      return _LocationPreview(
        memory: memory,
      );
    }

    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      height: 180,
      color: theme.colorScheme.surface,
      child: Icon(
        _typeIcon(memory.type),
        size: 48,
        color: BenTokens.gold,
      ),
    );
  }

  static IconData _typeIcon(
    MemoryType type,
  ) {
    switch (type) {
      case MemoryType.photo:
        return Icons.photo_outlined;

      case MemoryType.text:
        return Icons.edit_outlined;

      case MemoryType.video:
        return Icons.videocam_outlined;

      case MemoryType.music:
        return Icons.music_note_outlined;

      case MemoryType.location:
        return Icons.location_on_outlined;
    }
  }

  static String _typeTitle(
    MemoryType type,
  ) {
    switch (type) {
      case MemoryType.photo:
        return 'Fotoğraf anısı';

      case MemoryType.text:
        return 'Yazı anısı';

      case MemoryType.video:
        return 'Video anısı';

      case MemoryType.music:
        return 'Müzik anısı';

      case MemoryType.location:
        return 'Konum anısı';
    }
  }

  static String _formatDate(
    DateTime date,
  ) {
    return '${date.day.toString().padLeft(2, '0')}.'
        '${date.month.toString().padLeft(2, '0')}.'
        '${date.year} • '
        '${date.hour.toString().padLeft(2, '0')}:'
        '${date.minute.toString().padLeft(2, '0')}';
  }
}


// ======================================================
// VIDEO CARD
// ======================================================

class _VideoPreview extends StatefulWidget {
  final String videoPath;

  const _VideoPreview({
    required this.videoPath,
  });

  @override
  State<_VideoPreview> createState() =>
      _VideoPreviewState();
}

class _VideoPreviewState
    extends State<_VideoPreview> {
  VideoPlayerController? _controller;

  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _initializeVideo();
  }

  Future<void> _initializeVideo() async {
    try {
      final controller =
          VideoPlayerController.file(
        File(widget.videoPath),
      );

      _controller = controller;

      await controller.initialize();

      await controller.setLooping(true);

      // Ana sayfadaki videolar sessiz başlasın.
      await controller.setVolume(0);

      await controller.play();

      if (!mounted) return;

      setState(() {});
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _hasError = true;
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _togglePlayback() {
    final controller = _controller;

    if (controller == null ||
        !controller.value.isInitialized) {
      return;
    }

    setState(() {
      if (controller.value.isPlaying) {
        controller.pause();
      } else {
        controller.play();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_hasError) {
      return const _ErrorPreview(
        icon: Icons.video_file_outlined,
      );
    }

    final controller = _controller;

    if (controller == null ||
        !controller.value.isInitialized) {
      final theme = Theme.of(context);
      return Container(
        width: double.infinity,
        height: 205,
        color: theme.colorScheme.surface,
        child: const Center(
          child: CircularProgressIndicator(
            color: BenTokens.gold,
          ),
        ),
      );
    }

    return Container(
      width: double.infinity,
      height: 205,
      color: Theme.of(context).colorScheme.surface,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width:
                    controller.value.size.width,
                height:
                    controller.value.size.height,
                child: VideoPlayer(
                  controller,
                ),
              ),
            ),
          ),

          // Hafif karartma.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin:
                        Alignment.topCenter,
                    end:
                        Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(
                        alpha: 0.05,
                      ),
                      Colors.black.withValues(
                        alpha: 0.18,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Ortadaki oynat / durdur.
          GestureDetector(
            onTap: _togglePlayback,
            child: AnimatedOpacity(
              opacity:
                  controller.value.isPlaying
                      ? 0.0
                      : 1.0,
              duration:
                  const Duration(
                milliseconds: 180,
              ),
              child: Container(
                width: 60,
                height: 60,
                decoration:
                    const BoxDecoration(
                  color: BenTokens.cyan,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  controller.value.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: BenTokens.ink,
                  size: 34,
                ),
              ),
            ),
          ),

          // Video etiketi.
          Positioned(
            left: 12,
            top: 12,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(
                horizontal: 9,
                vertical: 5,
              ),
              decoration:
                  BoxDecoration(
                color: Colors.black54,
                borderRadius:
                    BorderRadius.circular(20),
              ),
              child: const Row(
                mainAxisSize:
                    MainAxisSize.min,
                children: [
                  Icon(
                    Icons
                        .videocam_outlined,
                    color: BenTokens.cyan,
                    size: 15,
                  ),
                  SizedBox(width: 5),
                  Text(
                    'Video',
                    style: TextStyle(
                      color: BenTokens.white,
                      fontSize: 11,
                      fontWeight:
                          FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Süre.
          Positioned(
            right: 12,
            bottom: 12,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 4,
              ),
              decoration:
                  BoxDecoration(
                color: Colors.black54,
                borderRadius:
                    BorderRadius.circular(12),
              ),
              child: Text(
                _formatDuration(
                  controller.value.position,
                ),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight:
                      FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDuration(
    Duration duration,
  ) {
    final minutes =
        duration.inMinutes
            .remainder(60)
            .toString()
            .padLeft(2, '0');

    final seconds =
        duration.inSeconds
            .remainder(60)
            .toString()
            .padLeft(2, '0');

    return '$minutes:$seconds';
  }
}


// ======================================================
// MUSIC PREVIEW
// ======================================================

class _MusicMemoryPreview extends StatelessWidget {
  const _MusicMemoryPreview({required this.memory});

  final Memory memory;

  @override
  Widget build(BuildContext context) {
    final title = memory.title?.trim().isNotEmpty == true
        ? memory.title!.trim()
        : 'Bir sesin hikâyesi';
    final description = (memory.text ?? memory.description ?? '').trim();

    return Container(
      width: double.infinity,
      height: 190,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF102C39),
            Color(0xFF101C31),
            Color(0xFF17172C),
          ],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -20,
            top: -36,
            child: Container(
              width: 180,
              height: 180,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    BenTokens.cyan.withValues(alpha: .16),
                    const Color(0xFF5578DB).withValues(alpha: .08),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            right: 22,
            top: 28,
            child: _MusicRecordDisc(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(19, 17, 112, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.graphic_eq_rounded,
                      color: BenTokens.cyan,
                      size: 15,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'BEN MUSIC',
                      style: TextStyle(
                        color: BenTokens.cyan.withValues(alpha: .94),
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    height: 1.13,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -.3,
                  ),
                ),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFB7C8D3),
                      fontSize: 10,
                      height: 1.3,
                    ),
                  ),
                ],
                const Spacer(),
                const SizedBox(
                  width: 100,
                  height: 19,
                  child: CustomPaint(
                    painter: _MusicWaveformPainter(),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            right: 12,
            bottom: 11,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: .24),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: BenTokens.cyan.withValues(alpha: .24)),
              ),
              child: const Text(
                'MÜZİK ANI',
                style: TextStyle(
                  color: Color(0xFFB8F6F0),
                  fontSize: 8,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .8,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MusicRecordDisc extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      width: 116,
      height: 116,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const RadialGradient(
          colors: [
            Color(0xFF33465D),
            Color(0xFF10151F),
            Color(0xFF070B12),
          ],
          stops: [0, .52, 1],
        ),
        border: Border.all(color: BenTokens.cyan.withValues(alpha: .34), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: BenTokens.cyan.withValues(alpha: .16),
            blurRadius: 22,
            spreadRadius: 1,
          ),
        ],
      ),
      child: Center(
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [BenTokens.cyan, Color(0xFF347BD5)],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: .48)),
          ),
          child: const Icon(Icons.music_note_rounded, color: BenTokens.ink, size: 19),
        ),
      ),
    );
  }
}

class _MusicWaveformPainter extends CustomPainter {
  const _MusicWaveformPainter();

  static const _levels = <double>[
    .30, .52, .78, .43, .92, .62, .35, .72, .98, .54,
    .31, .66, .84, .42, .70, .94, .50, .34, .76, .56,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = BenTokens.cyan.withValues(alpha: .82)
      ..style = PaintingStyle.fill;
    const gap = 3.0;
    final barWidth = (size.width - gap * (_levels.length - 1)) / _levels.length;
    for (var i = 0; i < _levels.length; i++) {
      final barHeight = size.height * _levels[i];
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          i * (barWidth + gap),
          (size.height - barHeight) / 2,
          barWidth,
          barHeight,
        ),
        const Radius.circular(2),
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MusicWaveformPainter oldDelegate) => false;
}

// ======================================================
// TEXT PREVIEW
// ======================================================

class _TextMemoryPreview extends StatelessWidget {
  const _TextMemoryPreview({required this.memory});

  final Memory memory;

  @override
  Widget build(BuildContext context) {
    final style = MemoryTextCardStyle.fromKey(memory.textCardStyle);
    final title = memory.title?.trim() ?? '';
    final body = (memory.text ?? '').trim();

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 190),
      padding: const EdgeInsets.fromLTRB(19, 17, 19, 19),
      decoration: BoxDecoration(
        color: style.background,
        border: Border.all(color: style.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 27,
                height: 27,
                decoration: BoxDecoration(
                  color: style.avatarBackground,
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.format_quote_rounded, color: style.accent, size: 17),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'BEN  ·  YAZI',
                  style: TextStyle(
                    color: style.accent,
                    fontSize: 9,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.15,
                  ),
                ),
              ),
              Icon(Icons.auto_awesome_rounded, color: style.accent, size: 15),
            ],
          ),
          if (title.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: style.foreground,
                fontSize: 16,
                height: 1.18,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            body,
            maxLines: title.isEmpty ? 6 : 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              height: 1.42,
              fontWeight: FontWeight.w600,
              letterSpacing: -.15,
              color: style.foreground,
            ),
          ),
          const Spacer(),
          const SizedBox(height: 14),
          Container(height: 1, color: style.divider),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.favorite_border_rounded, color: style.foreground.withValues(alpha: .62), size: 15),
              const SizedBox(width: 13),
              Icon(Icons.chat_bubble_outline_rounded, color: style.foreground.withValues(alpha: .62), size: 15),
              const SizedBox(width: 13),
              Icon(Icons.ios_share_rounded, color: style.foreground.withValues(alpha: .62), size: 15),
              const Spacer(),
              Text(
                style.label.toUpperCase(),
                style: TextStyle(
                  color: style.accent,
                  fontSize: 8,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .65,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ======================================================
// LOCATION PREVIEW
// ======================================================

class _LocationPreview extends StatelessWidget {
  const _LocationPreview({required this.memory});

  final Memory memory;

  @override
  Widget build(BuildContext context) {
    final title = memory.title?.trim().isNotEmpty == true
        ? memory.title!.trim()
        : 'Bir yerde bıraktığın anı';
    final description = (memory.description ?? '').trim();
    return Container(
      width: double.infinity,
      height: 190,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 15),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF102D32), Color(0xFF101B29), Color(0xFF0B121C)],
        ),
      ),
      child: Stack(
        children: [
          Positioned(
            right: -4,
            top: -18,
            child: Icon(Icons.explore_rounded, size: 118, color: BenTokens.cyan.withValues(alpha: .055)),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.place_rounded, color: BenTokens.cyan, size: 15),
                  SizedBox(width: 6),
                  Text(
                    'BEN PLACES',
                    style: TextStyle(
                      color: BenTokens.cyan,
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.35,
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: BenTokens.white,
                  fontSize: 19,
                  height: 1.13,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (description.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: BenTokens.muted, fontSize: 10),
                ),
              ],
              const SizedBox(height: 9),
              if (memory.hasLocation)
                Row(
                  children: [
                    const Icon(Icons.my_location_rounded, color: BenTokens.cyan, size: 12),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        '${memory.latitude!.toStringAsFixed(4)}, ${memory.longitude!.toStringAsFixed(4)}',
                        style: const TextStyle(
                          color: Color(0xFFB4CDD0),
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Text(
                      'KONUM ANI',
                      style: TextStyle(
                        color: BenTokens.cyan,
                        fontSize: 8,
                        fontWeight: FontWeight.w900,
                        letterSpacing: .8,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ======================================================
// TYPE ICON
// ======================================================

class _TypeIcon
    extends StatelessWidget {
  final MemoryType type;

  const _TypeIcon({
    required this.type,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: BenTokens.gold.withValues(alpha: .12),
        shape: BoxShape.circle,
        border: Border.all(color: BenTokens.gold.withValues(alpha: .24)),
      ),
      child: Icon(
        MemoryCard._typeIcon(type),
        size: 18,
        color: BenTokens.gold,
      ),
    );
  }
}


// ======================================================
// ERROR
// ======================================================

class _ErrorPreview
    extends StatelessWidget {
  final IconData icon;

  const _ErrorPreview({
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 205,
      color: Theme.of(context).brightness == Brightness.dark
          ? BenTokens.panel2
          : BenTokens.paper,
      child: Icon(
        icon,
        size: 48,
        color: BenTokens.gold,
      ),
    );
  }
}