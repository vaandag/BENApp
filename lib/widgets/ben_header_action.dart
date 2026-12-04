import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

enum BenHeaderActionType { notifications, search, more }

/// BEN üst çubuğu için özel çizgi ikonları ve cam görünümlü dokunma alanı.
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

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final lineColor = dark ? const Color(0xFFE8F3F0) : BenTokens.ink;
    final surfaceColors = dark
        ? const [Color(0xFF29443E), Color(0xFF142722), Color(0xFF091512)]
        : const [Color(0xFFFFFFFF), Color(0xFFE2F0EB), Color(0xFFC6DAD2)];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Tooltip(
        message: _tooltip,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: surfaceColors,
            ),
            border: Border.all(color: BenTokens.cyan.withValues(alpha: dark ? .42 : .35)),
            boxShadow: [
              BoxShadow(color: BenTokens.cyan.withValues(alpha: dark ? .16 : .13), blurRadius: 12, offset: const Offset(0, 4)),
              BoxShadow(color: Colors.white.withValues(alpha: dark ? .10 : .9), blurRadius: 2, offset: const Offset(-1, -1)),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: BenTokens.cyan.withValues(alpha: dark ? .24 : .19), width: 1),
            ),
            child: InkWell(
              customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              onTap: onTap,
              splashColor: BenTokens.gold.withValues(alpha: .14),
              child: SizedBox(
                width: 42,
                height: 42,
                child: CustomPaint(
                  painter: _BenHeaderActionPainter(type, lineColor: lineColor, accentColor: BenTokens.cyanBright),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BenHeaderActionPainter extends CustomPainter {
  final BenHeaderActionType type;

  final Color lineColor;
  final Color accentColor;

  const _BenHeaderActionPainter(
    this.type, {
    required this.lineColor,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate((size.width - 24) / 2, (size.height - 24) / 2);
    final white = Paint()
      ..color = lineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final gold = Paint()
      ..color = accentColor
      ..style = PaintingStyle.fill;

    switch (type) {
      case BenHeaderActionType.search:
        // A small BEN compass lens rather than a stock magnifying glass.
        canvas.drawCircle(const Offset(9.5, 9.5), 6.8, white);
        canvas.drawLine(const Offset(14.5, 14.5), const Offset(20.5, 20.5), white);
        canvas.drawLine(const Offset(9.5, 0.8), const Offset(9.5, 2.1), gold);
        canvas.drawLine(const Offset(9.5, 16.9), const Offset(9.5, 18.2), gold);
        canvas.drawLine(const Offset(0.8, 9.5), const Offset(2.1, 9.5), gold);
        canvas.drawLine(const Offset(16.9, 9.5), const Offset(18.2, 9.5), gold);
        final compass = Path()
          ..moveTo(11.8, 7.0)
          ..lineTo(10.2, 11.0)
          ..lineTo(7.2, 12.0)
          ..lineTo(8.2, 8.2)
          ..close();
        canvas.drawPath(compass, gold);
        break;
      case BenHeaderActionType.notifications:
        // A signal bell with a distinct gold activity spark.
        final bell = Path()
          ..moveTo(5.0, 16.8)
          ..cubicTo(6.3, 15.4, 6.8, 14.2, 6.8, 12.0)
          ..lineTo(6.8, 9.7)
          ..cubicTo(6.8, 6.5, 8.8, 4.4, 12, 4.4)
          ..cubicTo(15.2, 4.4, 17.2, 6.5, 17.2, 9.7)
          ..lineTo(17.2, 12.0)
          ..cubicTo(17.2, 14.2, 17.7, 15.4, 19.0, 16.8)
          ..close();
        canvas.drawPath(bell, white);
        canvas.drawLine(const Offset(5.0, 16.8), const Offset(19.0, 16.8), white);
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(12, 18.8), radius: 2.1),
          0,
          3.14159,
          false,
          white,
        );
        canvas.drawLine(const Offset(19.0, 7.0), const Offset(21.0, 5.0), gold);
        canvas.drawLine(const Offset(20.0, 9.0), const Offset(22.0, 9.0), gold);
        canvas.drawCircle(const Offset(19.0, 3.8), 1.5, gold);
        break;
      case BenHeaderActionType.more:
        for (final x in [6.0, 12.0, 18.0]) {
          canvas.drawCircle(Offset(x, 12), 1.55, white);
        }
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BenHeaderActionPainter oldDelegate) =>
      oldDelegate.type != type ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.accentColor != accentColor;
}
