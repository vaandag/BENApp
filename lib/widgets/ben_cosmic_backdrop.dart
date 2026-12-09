import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// A quiet, shared cosmic texture used behind BEN surfaces.
class BenCosmicBackdrop extends StatelessWidget {
  final bool dark;
  const BenCosmicBackdrop({super.key, this.dark = true});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: CustomPaint(
        painter: _BenCosmicPainter(dark: dark),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _BenCosmicPainter extends CustomPainter {
  final bool dark;
  const _BenCosmicPainter({required this.dark});

  static const _stars = <(double, double, double)>[
    (.06, .11, .8), (.18, .24, 1.0), (.33, .08, .7), (.48, .17, .9),
    (.64, .10, .7), (.79, .22, 1.0), (.93, .13, .8), (.12, .47, .7),
    (.29, .61, .9), (.45, .42, .7), (.73, .52, 1.0), (.88, .68, .8),
    (.15, .82, .7), (.57, .77, .8), (.82, .90, .7), (.39, .94, .6),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final nebulae = [
      (Offset(size.width * .18, size.height * .22), size.width * .48,
          BenTokens.cyan.withValues(alpha: dark ? .075 : .035)),
      (Offset(size.width * .86, size.height * .46), size.width * .42,
          BenTokens.cyanDeep.withValues(alpha: dark ? .055 : .025)),
      (Offset(size.width * .55, size.height * .86), size.width * .35,
          BenTokens.gold.withValues(alpha: dark ? .035 : .018)),
    ];
    for (final g in nebulae) {
      final paint = Paint()
        ..shader = RadialGradient(
          colors: [g.$3, g.$3.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: g.$1, radius: g.$2));
      canvas.drawCircle(g.$1, g.$2, paint);
    }

    final orbit = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = BenTokens.cyan.withValues(alpha: dark ? .065 : .035);
    final goldOrbit = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7
      ..color = BenTokens.gold.withValues(alpha: dark ? .045 : .022);
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * .82, size.height * .28),
        width: size.width * 1.08,
        height: size.height * .27,
      ),
      math.pi * .96,
      math.pi * .66,
      false,
      orbit,
    );
    canvas.drawArc(
      Rect.fromCenter(
        center: Offset(size.width * .13, size.height * .63),
        width: size.width * .82,
        height: size.height * .22,
      ),
      math.pi * 1.58,
      math.pi * .5,
      false,
      goldOrbit,
    );

    for (final star in _stars) {
      canvas.drawCircle(
        Offset(size.width * star.$1, size.height * star.$2),
        star.$3,
        Paint()..color = Colors.white.withValues(alpha: dark ? .24 : .12),
      );
    }

    // Printed-circuit traces with small terminal nodes.
    final traces = <(Color, List<Offset>)>[
      (BenTokens.red.withValues(alpha: dark ? .18 : .07), [
        const Offset(-.04, .27), const Offset(.16, .27), const Offset(.23, .34),
        const Offset(.23, .43), const Offset(.37, .43),
      ]),
      (BenTokens.red.withValues(alpha: dark ? .14 : .05), [
        const Offset(.79, -.03), const Offset(.79, .12), const Offset(.71, .20),
        const Offset(.71, .31), const Offset(.60, .40),
      ]),
      (BenTokens.cyan.withValues(alpha: dark ? .15 : .06), [
        const Offset(-.03, .68), const Offset(.12, .68), const Offset(.19, .61),
        const Offset(.32, .61), const Offset(.39, .55),
      ]),
      (BenTokens.cyan.withValues(alpha: dark ? .12 : .05), [
        const Offset(1.04, .58), const Offset(.87, .58), const Offset(.80, .66),
        const Offset(.80, .76), const Offset(.68, .86),
      ]),
    ];
    for (final trace in traces) {
      final paint = Paint()
        ..color = trace.$1
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final path = Path();
      final points = trace.$2;
      path.moveTo(points.first.dx * size.width, points.first.dy * size.height);
      for (final point in points.skip(1)) {
        path.lineTo(point.dx * size.width, point.dy * size.height);
      }
      canvas.drawPath(path, paint);
      final end = points.last;
      canvas.drawCircle(
        Offset(end.dx * size.width, end.dy * size.height),
        2,
        Paint()..color = trace.$1.withValues(alpha: .8),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BenCosmicPainter oldDelegate) =>
      oldDelegate.dark != dark;
}
