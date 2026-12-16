import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// A crisp, scalable redraw of BEN's original yellow eye-pin mark.
/// It intentionally keeps the recognizable gold pin, glossy black eye and
/// ground-position rings while omitting the app-icon square background.
class BENMarkGlyph extends StatelessWidget {
  const BENMarkGlyph({
    super.key,
    this.size = 44,
    this.glow = true,
  });

  final double size;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'BEN logo',
      image: true,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          key: const ValueKey('ben-original-mark-painter'),
          painter: _BENMarkGlyphPainter(glow: glow),
        ),
      ),
    );
  }
}

class _BENMarkGlyphPainter extends CustomPainter {
  const _BENMarkGlyphPainter({required this.glow});

  final bool glow;

  static const Color _yellow = Color(0xFFFFD400);
  static const Color _yellowLight = Color(0xFFFFF18A);
  static const Color _yellowDeep = Color(0xFFE99D00);
  static const Color _amber = Color(0xFF9E5E00);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);

    // Ground rings sit behind the pin and anchor the location metaphor.
    final orbitRect = const Rect.fromLTRB(17, 77, 83, 94);
    if (glow) {
      canvas.drawOval(
        orbitRect,
        Paint()
          ..color = _yellow.withValues(alpha: .28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.5),
      );
    }
    canvas.drawOval(
      orbitRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..shader = const LinearGradient(
          colors: [_amber, _yellowLight, _yellow, _yellowDeep],
        ).createShader(orbitRect),
    );
    canvas.drawOval(
      const Rect.fromLTRB(25, 79.5, 75, 90.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.1
        ..color = _yellow.withValues(alpha: .78),
    );
    canvas.drawOval(
      const Rect.fromLTRB(38, 82, 62, 88),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = _yellowLight.withValues(alpha: .88),
    );

    // Main map-pin silhouette, with a broad rounded head and a tapered point.
    final pin = Path()
      ..moveTo(50, 9)
      ..cubicTo(31.5, 9, 21.2, 21.1, 21.2, 39.2)
      ..cubicTo(21.2, 53.2, 36.4, 69.5, 50, 86)
      ..cubicTo(63.6, 69.5, 78.8, 53.2, 78.8, 39.2)
      ..cubicTo(78.8, 21.1, 68.5, 9, 50, 9)
      ..close();

    if (glow) {
      canvas.drawPath(
        pin,
        Paint()
          ..color = _yellow.withValues(alpha: .35)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }
    canvas.drawPath(
      pin,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_yellowLight, _yellow, Color(0xFFFFC000), _yellowDeep],
          stops: [0, .26, .68, 1],
        ).createShader(const Rect.fromLTRB(18, 8, 82, 88)),
    );
    canvas.drawPath(
      pin,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.05
        ..color = const Color(0xFFFFEF83).withValues(alpha: .92),
    );

    // A narrow side highlight gives the gold body a rounded, polished edge.
    final bodyHighlight = Path()
      ..moveTo(28.7, 49)
      ..cubicTo(32.4, 61, 43.6, 73.8, 49.8, 82)
      ..cubicTo(43.8, 65.5, 37.2, 56.1, 35.2, 46);
    canvas.drawPath(
      bodyHighlight,
      Paint()
        ..color = _yellowLight.withValues(alpha: .22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );

    // Raised golden bezel around the glossy black eye.
    const bezel = Rect.fromLTRB(25.5, 14.5, 74.5, 59.5);
    canvas.drawOval(
      bezel,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_yellowLight, _yellow, Color(0xFFF4AD00)],
        ).createShader(bezel),
    );
    canvas.drawOval(
      bezel,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = const Color(0xFFFFF6B8),
    );

    const eyeRect = Rect.fromLTRB(31, 20.5, 69, 54);
    canvas.drawOval(
      eyeRect,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.32, -.62),
          radius: 1.05,
          colors: [Color(0xFF3A3E48), Color(0xFF11141B), Color(0xFF020306)],
          stops: [0, .38, 1],
        ).createShader(eyeRect),
    );
    canvas.drawOval(
      eyeRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..color = const Color(0xFF4B3B11).withValues(alpha: .92),
    );

    // Cool silver reflection in the upper-right of the glass.
    final glassReflection = Path()
      ..moveTo(49, 22.5)
      ..cubicTo(57.2, 18.5, 66.2, 24.2, 67.2, 34.0)
      ..cubicTo(67.8, 39.0, 65.6, 43.0, 62.1, 44.7)
      ..cubicTo(61.0, 35.5, 56.0, 28.3, 49, 22.5)
      ..close();
    canvas.drawPath(
      glassReflection,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFFB8C0D0),
            Color(0xFF596273),
            Color(0x00252A35),
          ],
          stops: [0, .48, 1],
        ).createShader(const Rect.fromLTRB(48, 20, 69, 46)),
    );

    // Distinct white glint: this is the eye's most recognizable detail.
    canvas.drawOval(
      const Rect.fromLTRB(37.3, 27.6, 51.8, 42.5),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFE5E8F0)],
        ).createShader(const Rect.fromLTRB(37.3, 27.6, 51.8, 42.5)),
    );
    canvas.drawOval(
      const Rect.fromLTRB(35.5, 25.8, 53.2, 44.1),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7
        ..color = Colors.white.withValues(alpha: .18),
    );

    // Small curved highlight on the bezel echoes the original 3D app icon.
    canvas.drawArc(
      const Rect.fromLTRB(28.3, 16.2, 71.8, 58.1),
      3.45,
      1.72,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: .28)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BENMarkGlyphPainter oldDelegate) =>
      oldDelegate.glow != glow;
}

/// The original yellow BEN brand artwork is the single source of truth.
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
