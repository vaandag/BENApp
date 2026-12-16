import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The paper-like signature frame shared by BEN text memories and exports.
class BENTextCardFrame extends StatelessWidget {
  const BENTextCardFrame({
    super.key,
    required this.backgroundColor,
    required this.child,
    this.authorLabel = 'BEN',
    this.showAuthorLabel = true,
    this.padding = const EdgeInsets.fromLTRB(21, 16, 21, 78),
    this.constraints,
    this.expandContent = false,
    this.stampSize = 60,
    this.logoSize = 58,
  });

  final Color backgroundColor;
  final Widget child;
  final String authorLabel;
  final bool showAuthorLabel;
  final EdgeInsetsGeometry padding;
  final BoxConstraints? constraints;
  final bool expandContent;
  final double stampSize;
  final double logoSize;

  static const String logoAsset = 'assets/branding/benapp_wordmark_clean.png';

  @override
  Widget build(BuildContext context) {
    final ink = backgroundColor.computeLuminance() > .42
        ? const Color(0xFF171B1D)
        : const Color(0xFFE8F0EF);
    final label = authorLabel.trim().replaceFirst(RegExp(r'^@'), '');
    final displayName = label.isEmpty ? 'BEN' : label;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        ConstrainedBox(
          constraints: constraints ?? const BoxConstraints(),
          child: CustomPaint(
            painter: _PaperCardPainter(
              backgroundColor: backgroundColor,
              outlineColor: ink,
            ),
            child: Padding(
              padding: padding,
              child: Column(
              mainAxisSize: expandContent ? MainAxisSize.max : MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showAuthorLabel) ...[
                  Text(
                    '$displayName:',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ink,
                      fontSize: 12,
                      height: 1.15,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .12,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    height: 2.2,
                    decoration: BoxDecoration(
                      color: ink,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 18),
                ],
                if (expandContent) Expanded(child: child) else child,
              ],
              ),
            ),
          ),
        ),
        Positioned(
          right: 7,
          bottom: 7,
          child: Container(
            width: stampSize,
            height: stampSize,
            padding: const EdgeInsets.all(1),
            decoration: BoxDecoration(
              color: const Color(0xFF050607),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: ink, width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: .22),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            alignment: Alignment.center,
            child: Image.asset(
              logoAsset,
              width: logoSize,
              height: logoSize,
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              semanticLabel: 'BEN tam logosu',
            ),
          ),
        ),
      ],
    );
  }
}

/// A restrained hand-cut paper silhouette: organic edges without a noisy
/// distressed effect, keeping the post legible at feed and export sizes.
class _PaperCardPainter extends CustomPainter {
  const _PaperCardPainter({
    required this.backgroundColor,
    required this.outlineColor,
  });

  final Color backgroundColor;
  final Color outlineColor;

  Path _paperPath(Size size) {
    final width = size.width;
    final height = size.height;
    final path = Path()..moveTo(3, 3.1);

    for (double x = 16; x < width - 3; x += 13) {
      final edge = 2.8 + math.sin(x * .115) * 1.05 + math.sin(x * .037) * .45;
      path.lineTo(x, edge);
    }
    path.lineTo(width - 3, 3.2);

    for (double y = 16; y < height - 3; y += 14) {
      final edge = width - 3.0 + math.sin(y * .105 + .8) * 1.0;
      path.lineTo(edge, y);
    }
    path.lineTo(width - 3, height - 3);

    for (double x = width - 16; x > 3; x -= 13) {
      final edge = height - 3.0 + math.sin(x * .12 + 1.4) * 1.05;
      path.lineTo(x, edge);
    }
    path.lineTo(3, height - 3);

    for (double y = height - 16; y > 3; y -= 14) {
      final edge = 3.0 + math.sin(y * .10 + 2.1) * 1.0;
      path.lineTo(edge, y);
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 6 || size.height <= 6) return;

    final path = _paperPath(size);
    canvas.drawShadow(
      path,
      Colors.black.withValues(alpha: .20),
      5,
      true,
    );

    final fill = Paint()
      ..style = PaintingStyle.fill
      ..color = backgroundColor
      ..isAntiAlias = true;
    canvas.drawPath(path, fill);

    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.55
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = outlineColor
      ..isAntiAlias = true;
    canvas.drawPath(path, outline);
  }

  @override
  bool shouldRepaint(covariant _PaperCardPainter oldDelegate) =>
      oldDelegate.backgroundColor != backgroundColor ||
      oldDelegate.outlineColor != outlineColor;
}
