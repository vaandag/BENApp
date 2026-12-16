import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// BEN marka varlığının tek, gerçek görsel kaynağı.
/// Navigasyon ikonları veya harita pinleri bunun yerine geçmez.
/// Compact vector-drawn BEN location/eye mark for the discovery header.
/// The existing launcher artwork stays intact elsewhere in the app.
class BENMarkGlyph extends StatelessWidget {
  const BENMarkGlyph({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size.square(size),
        painter: _BENMarkGlyphPainter(),
      );
}

class _BENMarkGlyphPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 28, size.height / 28);

    final pin = Path()
      ..moveTo(14, 26)
      ..cubicTo(11.1, 22.2, 3.1, 15.7, 3.1, 10.9)
      ..cubicTo(3.1, 5.5, 7.4, 2.0, 14, 2.0)
      ..cubicTo(20.6, 2.0, 24.9, 5.5, 24.9, 10.9)
      ..cubicTo(24.9, 15.7, 16.9, 22.2, 14, 26)
      ..close();

    final fill = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [BenTokens.cyanBright, BenTokens.cyan, BenTokens.cyanDeep],
      ).createShader(const Rect.fromLTWH(2, 1, 24, 26));
    canvas.drawPath(pin, fill);
    canvas.drawPath(
      pin,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8
        ..color = BenTokens.cyanSoft.withValues(alpha: .9),
    );

    final eye = RRect.fromRectAndRadius(
      const Rect.fromLTWH(6.0, 5.8, 16.0, 10.1),
      const Radius.circular(5.2),
    );
    canvas.drawRRect(eye, Paint()..color = BenTokens.ink);
    canvas.drawRRect(
      eye,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8
        ..color = Colors.white.withValues(alpha: .18),
    );
    canvas.drawOval(
      const Rect.fromLTWH(8.1, 7.0, 5.2, 6.0),
      Paint()..color = Colors.white.withValues(alpha: .95),
    );
    canvas.drawOval(
      const Rect.fromLTWH(13.0, 6.7, 6.9, 7.1),
      Paint()..color = Colors.white.withValues(alpha: .14),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BENMarkGlyphPainter oldDelegate) => false;
}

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
