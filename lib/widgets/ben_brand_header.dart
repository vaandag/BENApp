import 'package:flutter/material.dart';

import 'ben_mark.dart';

/// Compact brand mark used in the shared app header.
/// Always uses the original yellow BEN artwork, never a substitute glyph.
class BENBrandHeader extends StatelessWidget {
  final String? subtitle;
  final VoidCallback? onTap;

  const BENBrandHeader({super.key, this.subtitle, this.onTap});

  @override
  Widget build(BuildContext context) {
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const BENMark(size: 38, glow: false),
        if (subtitle != null) ...[
          const SizedBox(width: 7),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .62),
            ),
          ),
        ],
      ],
    );

    if (onTap == null) return content;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: content,
    );
  }
}
