import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import 'ben_social_icons.dart';

enum BenHeaderActionType { notifications, messages, search, more }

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
        BenHeaderActionType.messages => 'Mesajlar',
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
        BenHeaderActionType.messages => const Icon(
            Icons.forum_outlined,
            size: 21,
            color: BenTokens.cyanBright,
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
          customBorder: const CircleBorder(),
          splashColor: BenTokens.cyan.withValues(alpha: .12),
          highlightColor: BenTokens.cyan.withValues(alpha: .045),
          child: SizedBox(
            width: 36,
            height: 42,
            child: Center(child: _icon()),
          ),
        ),
      ),
    );
  }
}
