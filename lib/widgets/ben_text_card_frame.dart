import 'package:flutter/material.dart';



/// A consistent BEN signature for shareable text memories.
///
/// The circular mark is seated in the lower-right corner and uses the same
/// dark stroke as the card outline, so it reads as one continuous frame.
class BENTextCardFrame extends StatelessWidget {
  const BENTextCardFrame({
    super.key,
    required this.backgroundColor,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 66),
    this.constraints,
    this.borderRadius = 18,
    this.borderWidth = 1.7,
    this.stampSize = 54,
    this.logoSize = 44,
  });

  final Color backgroundColor;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final BoxConstraints? constraints;
  final double borderRadius;
  final double borderWidth;
  final double stampSize;
  final double logoSize;

  static const Color frameColor = Color(0xFF101314);

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: double.infinity,
          constraints: constraints,
          padding: padding,
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(color: frameColor, width: borderWidth),
          ),
          child: child,
        ),
        Positioned(
          right: 11,
          bottom: 9,
          child: Container(
            width: stampSize,
            height: stampSize,
            decoration: BoxDecoration(
              color: backgroundColor,
              shape: BoxShape.circle,
              border: Border.all(color: frameColor, width: borderWidth),
            ),
            alignment: Alignment.center,
            child: ClipOval(
              child: Image.asset(
                'assets/branding/benapp_wordmark_clean.png',
                width: logoSize,
                height: logoSize,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.high,
                semanticLabel: 'BEN tam logosu',
              ),
            ),
          ),
        ),
      ],
    );
  }
}
