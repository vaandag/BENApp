import 'package:flutter/material.dart';

/// BEN design system: deep space surfaces, electric turquoise and warm memory gold.
class BenTokens {
  BenTokens._();

  // Primary BEN accent.
  static const cyan = Color(0xFF25D6C8);
  static const cyanBright = Color(0xFF63F3E5);
  static const cyanSoft = Color(0xFFA5FFF4);
  static const cyanDeep = Color(0xFF138F89);
  static const messageOutgoingSurface = Color(0xFF164C4A);
  static const gold = Color(0xFFFFC857);
  static const goldBright = Color(0xFFFFDE91);
  static const red = Color(0xFFFF526B);
  static const redBright = Color(0xFFFF8192);
  static const redGlow = Color(0xAAFF526B);
  static const cyanGlow = Color(0xAA25D6C8);
  static const cyanShadow = Color(0x5525D6C8);
  static const violet = Color(0xFF8B7CFF);

  // Space-inspired neutral surfaces. Avoid purple/red casts in shared UI.
  static const ink = Color(0xFF050B10);
  static const night = Color(0xFF071117);
  static const night2 = Color(0xFF0A171E);
  static const navy = Color(0xFF0D1D24);
  static const panel = Color(0xFF10242B);
  static const panel2 = Color(0xFF15313A);
  static const line = Color(0xFF214650);
  static const paper = Color(0xFFF2F8F7);
  static const white = Color(0xFFF4FBFA);
  static const muted = Color(0xFF91AEB2);
  static const danger = Color(0xFFFF526B);
  static const success = Color(0xFF25D6C8);

  static const radiusSm = 12.0;
  static const radiusMd = 18.0;
  static const radiusLg = 22.0;
  static const radiusXl = 28.0;

  static const space1 = 4.0;
  static const space2 = 8.0;
  static const space3 = 12.0;
  static const space4 = 16.0;
  static const space5 = 20.0;
  static const space6 = 24.0;
  static const space7 = 28.0;
  static const space8 = 32.0;
  static const space10 = 40.0;
  static const space12 = 48.0;
  static const space16 = 64.0;

  static const borderHairline = 0.6;
  static const borderThin = 1.0;
  static const borderFocus = 1.5;
  static const glassBorderDark = Color(0x1AFFFFFF);
  static const glassBorderLight = Color(0x1625D6C8);

  static const contentMaxWidth = 680.0;
  static const screenHorizontal = 16.0;
  static const screenHorizontalWide = 20.0;

  static const opacitySubtle = 0.06;
  static const opacitySoft = 0.10;
  static const opacityMedium = 0.16;
  static const opacityStrong = 0.24;

  static const motionFast = Duration(milliseconds: 180);
  static const motionStandard = Duration(milliseconds: 280);
  static const motionSlow = Duration(milliseconds: 420);
  static const motionCurve = Curves.easeOutCubic;
  static const motionReverseCurve = Curves.easeInCubic;

  static List<BoxShadow> softShadow(bool dark) => [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? .30 : .08),
          blurRadius: dark ? 28 : 20,
          offset: const Offset(0, 12),
        ),
      ];
}
