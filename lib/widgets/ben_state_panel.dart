import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import 'ben_surface.dart';

/// Shared empty, unavailable and recoverable error state for BEN pages.
class BenStatePanel extends StatelessWidget {
  const BenStatePanel({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.actionIcon = Icons.refresh_rounded,
    this.onAction,
    this.isError = false,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final IconData actionIcon;
  final VoidCallback? onAction;
  final bool isError;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = isError ? BenTokens.danger : BenTokens.cyan;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(BenTokens.space4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: BenTokens.contentMaxWidth,
          ),
          child: BenSurface(
            padding: EdgeInsets.all(
              compact ? BenTokens.space4 : BenTokens.space6,
            ),
            radius: const BorderRadius.all(
              Radius.circular(BenTokens.radiusLg),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(BenTokens.radiusMd),
                    border: Border.all(
                      color: accent.withValues(alpha: .28),
                    ),
                  ),
                  child: Icon(icon, color: accent, size: 24),
                ),
                const SizedBox(height: BenTokens.space3),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: BenTokens.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: BenTokens.space2),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: BenTokens.muted,
                    height: 1.45,
                  ),
                ),
                if (actionLabel != null && onAction != null) ...[
                  const SizedBox(height: BenTokens.space4),
                  OutlinedButton.icon(
                    onPressed: onAction,
                    icon: Icon(actionIcon, size: 17),
                    label: Text(actionLabel!),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: accent,
                      side: BorderSide(
                        color: accent.withValues(alpha: .38),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
