import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import 'ben_social_icons.dart';

enum BenHeaderActionType { notifications, search, more }

class BenHeaderAction extends StatelessWidget {
  final BenHeaderActionType type;
  final VoidCallback onTap;

  const BenHeaderAction({
    super.key,
    required this.type,
    required this.onTap,
  });

  String get _tooltip => switch (type) {
        BenHeaderActionType.notifications => 'Bildirimler',
        BenHeaderActionType.search => 'Ara',
        BenHeaderActionType.more => 'Daha fazla',
      };

  Widget _icon() => switch (type) {
        BenHeaderActionType.search => const BENSearchIcon(
            size: 22,
            color: BenTokens.white,
            accentColor: BenTokens.cyanBright,
          ),
        BenHeaderActionType.notifications => const BENNotificationIcon(
            size: 22,
            color: BenTokens.white,
            accentColor: BenTokens.cyanBright,
          ),
        BenHeaderActionType.more => const Icon(
            Icons.more_horiz_rounded,
            size: 24,
            color: BenTokens.white,
          ),
      };

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: _tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(13),
          splashColor: BenTokens.cyan.withValues(alpha: .16),
          highlightColor: BenTokens.cyan.withValues(alpha: .06),
          child: Ink(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  BenTokens.panel2.withValues(alpha: .88),
                  BenTokens.ink.withValues(alpha: .94),
                ],
              ),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(
                color: BenTokens.cyan.withValues(alpha: .22),
              ),
              boxShadow: [
                BoxShadow(
                  color: BenTokens.cyan.withValues(alpha: .055),
                  blurRadius: 10,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Center(child: _icon()),
          ),
        ),
      ),
    );
  }
}
