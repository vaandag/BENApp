import 'package:flutter/material.dart';

/// The feed header shows the central artwork from the original BEN launcher
/// asset. The image is scaled and clipped to remove the black rounded-square
/// app tile; no logo geometry or colours are redrawn.
class BENHeaderLogo extends StatelessWidget {
  const BENHeaderLogo({super.key});

  static const double displayWidth = 42;
  static const double displayHeight = 48;
  static const String assetPath = 'assets/branding/benapp_icon_clean.png';

  // Crop bounds in the original 1024px square artwork.
  static const double _sourceLeft = .18;
  static const double _sourceTop = .16;
  static const double _sourceWidth = .64;
  static const double _sourceHeight = .72;

  @override
  Widget build(BuildContext context) {
    final imageWidth = displayWidth / _sourceWidth;
    final imageHeight = displayHeight / _sourceHeight;

    return Semantics(
      label: 'BEN logo',
      image: true,
      child: SizedBox(
        width: displayWidth,
        height: displayHeight,
        child: ClipRect(
          key: const ValueKey('ben-header-logo-clip'),
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned(
                left: -imageWidth * _sourceLeft,
                top: -imageHeight * _sourceTop,
                width: imageWidth,
                height: imageHeight,
                child: Image.asset(
                  assetPath,
                  key: const ValueKey('ben-header-logo-image'),
                  width: imageWidth,
                  height: imageHeight,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.high,
                  alignment: Alignment.center,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full app-icon treatment remains available for places that intentionally
/// need the launcher artwork in its original black rounded-square frame.
class BENMark extends StatelessWidget {
  final double size;
  final bool glow;

  const BENMark({super.key, this.size = 44, this.glow = true});

  static const assetPath = BENHeaderLogo.assetPath;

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
            color: const Color(0xFFFFD400).withValues(alpha: .18),
            blurRadius: size * .28,
            spreadRadius: size * .015,
          ),
        ],
      ),
      child: image,
    );
  }
}
