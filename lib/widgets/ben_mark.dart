import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// The original yellow BEN app icon is kept intact for launcher/icon use.
/// In the feed header we crop only its central pin artwork from that same
/// 1024px asset, so the black rounded app-tile background disappears into
/// the feed's black canvas without redrawing or changing the logo.
class BENHeaderLogo extends StatefulWidget {
  const BENHeaderLogo({super.key});

  static const double displayWidth = 42;
  static const double displayHeight = 48;
  static const String assetPath = 'assets/branding/benapp_icon_clean.png';

  @override
  State<BENHeaderLogo> createState() => _BENHeaderLogoState();
}

class _BENHeaderLogoState extends State<BENHeaderLogo> {
  ui.Image? _sourceImage;
  ImageStream? _imageStream;
  ImageStreamListener? _imageListener;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolveLogo();
  }

  void _resolveLogo() {
    final stream = const AssetImage(BENHeaderLogo.assetPath)
        .resolve(createLocalImageConfiguration(context));
    if (_imageStream?.key == stream.key) return;

    if (_imageListener != null) {
      _imageStream?.removeListener(_imageListener!);
    }

    _imageStream = stream;
    _imageListener = ImageStreamListener((info, synchronousCall) {
      if (!mounted) return;
      setState(() => _sourceImage = info.image);
    });
    stream.addListener(_imageListener!);
  }

  @override
  void dispose() {
    if (_imageListener != null) {
      _imageStream?.removeListener(_imageListener!);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _sourceImage;
    return Semantics(
      label: 'BEN logo',
      image: true,
      child: SizedBox(
        width: BENHeaderLogo.displayWidth,
        height: BENHeaderLogo.displayHeight,
        child: image == null
            ? Image.asset(
                BENHeaderLogo.assetPath,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
              )
            : CustomPaint(
                key: const ValueKey('ben-header-logo-crop'),
                painter: _BENHeaderLogoPainter(image),
              ),
      ),
    );
  }
}

class _BENHeaderLogoPainter extends CustomPainter {
  const _BENHeaderLogoPainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    // The source bounds retain the complete gold pin, glass eye and orbital
    // rings while excluding the rounded black launcher tile and its border.
    final source = Rect.fromLTWH(
      image.width * .18,
      image.height * .16,
      image.width * .64,
      image.height * .72,
    );
    final destination = Offset.zero & size;
    canvas.drawImageRect(
      image,
      source,
      destination,
      Paint()
        ..filterQuality = FilterQuality.high
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant _BENHeaderLogoPainter oldDelegate) =>
      oldDelegate.image != image;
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
