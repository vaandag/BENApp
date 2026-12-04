import 'package:flutter/material.dart';

/// BEN uygulamasının ortak görsel dili: koyu teal, canlı mint ve yumuşak altın.
class BenTokens {
  BenTokens._();

  static const cyan = Color(0xFF35D6C0);
  static const cyanBright = Color(0xFF68E7D5);
  static const cyanSoft = Color(0xFFA6F0E6);
  static const cyanDeep = Color(0xFF238F82);
  static const gold = Color(0xFFE4C879);
  static const goldBright = Color(0xFFF4DEA3);

  static const ink = Color(0xFF07110F);
  static const night = Color(0xFF07110F);
  static const night2 = Color(0xFF0D1D18);
  static const navy = Color(0xFF10251F);
  static const panel = Color(0xFF142D28);
  static const panel2 = Color(0xFF1B3932);
  static const line = Color(0xFF2B4D44);
  static const paper = Color(0xFFF2F7F5);
  static const white = Color(0xFFF3F8F6);
  static const muted = Color(0xFF9DB8AE);
  static const danger = Color(0xFFFF6B70);
  static const success = Color(0xFF35D6C0);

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
  static const glassBorderLight = Color(0x160D3028);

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
