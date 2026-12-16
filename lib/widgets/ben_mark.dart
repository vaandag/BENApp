import 'package:flutter/material.dart';

/// Approved BEN artwork for platform launcher icons and in-app brand marks.
/// The startup screen intentionally retains its separate original asset.
class BENHeaderLogo extends StatelessWidget {
  const BENHeaderLogo({super.key});

  static const double displayWidth = 42;
  static const double displayHeight = 42;
  static const String assetPath = 'assets/branding/benapp_icon_approved.png';

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'BEN logo',
      image: true,
      child: Image.asset(
        assetPath,
        key: const ValueKey('ben-approved-logo-image'),
        width: displayWidth,
        height: displayHeight,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        semanticLabel: 'BEN',
      ),
    );
  }
}

/// Reusable full app-mark treatment. It uses the exact approved launcher
/// artwork rather than a separately drawn or restyled pin.
class BENMark extends StatelessWidget {
  final double size;
  final bool glow;

  const BENMark({super.key, this.size = 44, this.glow = true});

  static const assetPath = BENHeaderLogo.assetPath;

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      semanticLabel: 'BEN',
    );

    if (!glow) return image;

    return DecoratedBox(
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFFD400).withValues(alpha: .16),
            blurRadius: size * .24,
            spreadRadius: size * .012,
          ),
        ],
      ),
      child: image,
    );
  }
}
