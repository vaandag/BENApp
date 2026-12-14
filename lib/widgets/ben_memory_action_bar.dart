import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// One consistent set of memory actions for feed cards and the full-screen viewer.
class BENMemoryActionBar extends StatelessWidget {
  const BENMemoryActionBar({
    super.key,
    required this.liked,
    required this.pinned,
    required this.likeCount,
    required this.commentCount,
    required this.onLike,
    required this.onComment,
    required this.onPin,
    required this.onShare,
    this.commentsOpen = false,
    this.onMap,
  });

  final bool liked;
  final bool pinned;
  final bool commentsOpen;
  final int likeCount;
  final int commentCount;
  final VoidCallback onLike;
  final VoidCallback onComment;
  final VoidCallback onPin;
  final VoidCallback onShare;
  final VoidCallback? onMap;

  String _countLabel(String label, int count) {
    if (count <= 0) return label;
    if (count >= 1000000) {
      return '$label ${(count / 1000000).toStringAsFixed(1)}m';
    }
    if (count >= 10000) {
      return '$label ${(count / 1000).toStringAsFixed(1)}k';
    }
    return '$label $count';
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _MemoryAction(
            icon: liked ? Icons.favorite_rounded : Icons.favorite_border_rounded,
            tooltip: 'Beğen',
            label: _countLabel('Beğen', likeCount),
            active: liked,
            activeColor: BenTokens.danger,
            onTap: onLike,
          ),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: _MemoryAction(
            icon: Icons.mode_comment_outlined,
            tooltip: 'Yorum',
            label: _countLabel('Yorum', commentCount),
            active: commentsOpen,
            activeColor: BenTokens.cyan,
            onTap: onComment,
          ),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: _MemoryAction(
            icon: pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
            tooltip: pinned ? 'Sabitlemeyi kaldır' : 'Sabitle',
            label: pinned ? 'Sabitlendi' : 'Sabitle',
            active: pinned,
            activeColor: BenTokens.gold,
            onTap: onPin,
          ),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: _MemoryAction(
            icon: Icons.ios_share_rounded,
            tooltip: 'Paylaş',
            label: 'Paylaş',
            onTap: onShare,
          ),
        ),
        if (onMap != null) ...[
          const SizedBox(width: 6),
          _MapAction(onTap: onMap!),
        ],
      ],
    );
  }
}

class _MemoryAction extends StatelessWidget {
  const _MemoryAction({
    required this.icon,
    required this.tooltip,
    required this.label,
    required this.onTap,
    this.active = false,
    this.activeColor = BenTokens.cyan,
  });

  final IconData icon;
  final String tooltip;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final foreground = active
        ? activeColor
        : BenTokens.white.withValues(alpha: .78);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: AnimatedContainer(
            duration: BenTokens.motionFast,
            curve: BenTokens.motionCurve,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: active
                  ? activeColor.withValues(alpha: .12)
                  : Colors.white.withValues(alpha: .035),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: active
                    ? activeColor.withValues(alpha: .32)
                    : Colors.white.withValues(alpha: .075),
                width: .8,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 15, color: foreground),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 9,
                      height: 1,
                      fontWeight: FontWeight.w800,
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

class _MapAction extends StatelessWidget {
  const _MapAction({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Haritada göster',
      child: Material(
        color: BenTokens.gold.withValues(alpha: .11),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Stack(
              alignment: Alignment.center,
              children: [
                const Icon(Icons.map_outlined, size: 19, color: BenTokens.gold),
                Positioned(
                  right: 7,
                  top: 7,
                  child: Container(
                    width: 11,
                    height: 11,
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: BenTokens.gold,
                      shape: BoxShape.circle,
                    ),
                    child: Image.asset(
                      'assets/branding/ben_master_logo.png',
                      fit: BoxFit.contain,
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
