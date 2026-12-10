import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// BEN marka varlığının tek, gerçek görsel kaynağı.
/// Navigasyon ikonları veya harita pinleri bunun yerine geçmez.
class BENMark extends StatelessWidget {
  final double size;
  final bool glow;

  const BENMark({super.key, this.size = 44, this.glow = true});

  static const assetPath = 'assets/branding/benapp_icon_clean.png';

  @override
  Widget build(BuildContext context) {
    final image = ClipRRect(
      borderRadius: BorderRadius.circular(size * .22),
      child: Image.asset(
        assetPath,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        semanticLabel: 'BEN',
      ),
    );

    if (!glow) return image;

    return DecoratedBox(
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: BenTokens.cyan.withValues(alpha: .20),
            blurRadius: size * .28,
            spreadRadius: size * .015,
          ),
        ],
      ),
      child: image,
    );
  }
}
