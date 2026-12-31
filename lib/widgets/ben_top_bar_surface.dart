import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// Shared glass shell for every BEN primary and secondary top header.
class BenTopBarSurface extends StatelessWidget {
  final Widget child;
  final double height;
  final EdgeInsetsGeometry padding;

  const BenTopBarSurface({
    super.key,
    required this.child,
    this.height = 58,
    this.padding = const EdgeInsets.symmetric(horizontal: 9),
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 5, 12, 5),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            height: height,
            padding: padding,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [BenTokens.panel, BenTokens.navy, BenTokens.ink],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: BenTokens.cyan.withValues(alpha: .22),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: dark ? .16 : .05),
                  blurRadius: 20,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
