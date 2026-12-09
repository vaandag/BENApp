import 'package:flutter/material.dart';

/// BEN Neon Circuit: near-black surfaces, laser red and electric cyan.
class BenTokens {
  BenTokens._();

  // BEN Neon Circuit palette — sampled from the supplied red/cyan hardware reference.
  static const cyan = Color(0xFF28D7E5);
  static const cyanBright = Color(0xFF62F0F2);
  static const cyanSoft = Color(0xFF9AF7F5);
  static const cyanDeep = Color(0xFF167D91);
  static const gold = Color(0xFFFF315F);
  static const goldBright = Color(0xFFFF7895);
  static const red = Color(0xFFFF315F);
  static const redBright = Color(0xFFFF7895);
  static const redGlow = Color(0xAAFF315F);
  static const cyanGlow = Color(0xAA28D7E5);
  static const cyanShadow = Color(0x5528D7E5);
  static const violet = Color(0xFF9B26FF);

  static const ink = Color(0xFF08050B);
  static const night = Color(0xFF0A040E);
  static const night2 = Color(0xFF0E0717);
  static const navy = Color(0xFF100B1C);
  static const panel = Color(0xFF17101F);
  static const panel2 = Color(0xFF211323);
  static const line = Color(0xFF492333);
  static const paper = Color(0xFFF5EFF4);
  static const white = Color(0xFFF8F3F7);
  static const muted = Color(0xFFB7A5B5);
  static const danger = Color(0xFFFF365F);
  static const success = Color(0xFF28D7E5);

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
  static const glassBorderLight = Color(0x1628D7E5);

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
