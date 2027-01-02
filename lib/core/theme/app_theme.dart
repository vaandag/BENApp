import 'package:flutter/material.dart';
import 'app_tokens.dart';

class AppTheme {
  static const Color ink = BenTokens.ink;
  static const Color navy = BenTokens.navy;
  static const Color paper = BenTokens.paper;
  static const Color gold = BenTokens.gold;
  static const Color goldSoft = BenTokens.goldBright;

  AppTheme._();

  // BEN now uses one consistent neon-dark visual language across the app.
  static ThemeData light() => _build(Brightness.dark);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final surface = dark ? BenTokens.panel : Colors.white;
    final foreground = dark ? BenTokens.white : BenTokens.ink;
    final outline = dark
        ? BenTokens.line.withValues(alpha: .72)
        : BenTokens.ink.withValues(alpha: .10);

    final scheme = ColorScheme.fromSeed(
      seedColor: BenTokens.cyan,
      brightness: brightness,
    ).copyWith(
      primary: BenTokens.cyan,
      primaryContainer: const Color(0xFF15303A),
      onPrimaryContainer: BenTokens.cyanSoft,
      onPrimary: BenTokens.ink,
      secondary: BenTokens.gold,
      secondaryContainer: const Color(0xFF342B14),
      onSecondaryContainer: BenTokens.goldBright,
      onSecondary: BenTokens.ink,
      surface: surface,
      surfaceContainerLowest: BenTokens.night,
      surfaceContainerLow: BenTokens.night2,
      surfaceContainer: BenTokens.panel,
      surfaceContainerHigh: BenTokens.panel2,
      onSurface: foreground,
      outline: outline,
      error: BenTokens.danger,
    );

    const textTheme = TextTheme(
      displaySmall: TextStyle(fontSize: 27, fontWeight: FontWeight.w800, letterSpacing: -.8, height: 1.08),
      headlineSmall: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -.55, height: 1.12),
      titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -.25, height: 1.18),
      titleMedium: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: -.1, height: 1.22),
      titleSmall: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, height: 1.22),
      bodyLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.38),
      bodyMedium: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, height: 1.38),
      bodySmall: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, height: 1.34),
      labelLarge: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .05),
      labelMedium: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, letterSpacing: .12),
    );

    final fieldBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(BenTokens.radiusMd),
      borderSide: BorderSide(color: outline),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: dark ? BenTokens.night : BenTokens.paper,
      textTheme: textTheme,
      splashColor: BenTokens.cyan.withValues(alpha: dark ? .10 : .07),
      highlightColor: BenTokens.cyan.withValues(alpha: .04),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: BenTokens.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        toolbarHeight: 64,
        centerTitle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            bottom: Radius.circular(BenTokens.radiusLg),
          ),
          side: BorderSide(color: Color(0x3325D6C8), width: .8),
        ),
        iconTheme: const IconThemeData(
          color: BenTokens.cyanBright,
          size: 21,
        ),
        actionsIconTheme: const IconThemeData(
          color: BenTokens.cyanBright,
          size: 21,
        ),
        titleTextStyle: const TextStyle(
          color: BenTokens.white,
          fontSize: 16,
          fontWeight: FontWeight.w900,
          letterSpacing: -.25,
        ),
      ),
      tabBarTheme: const TabBarThemeData(
        indicatorColor: BenTokens.cyan,
        dividerColor: Colors.transparent,
        labelColor: BenTokens.cyanBright,
        unselectedLabelColor: BenTokens.muted,
        labelStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w900,
          letterSpacing: .1,
        ),
        unselectedLabelStyle: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: .05,
        ),
        indicatorSize: TabBarIndicatorSize.label,
      ),
      cardTheme: CardThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BenTokens.radiusLg),
          side: BorderSide(color: outline),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: dark ? const Color(0xF2071117) : Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: BenTokens.cyan.withValues(alpha: dark ? .16 : .12),
        height: 66,
        labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? BenTokens.panel2 : const Color(0xFFEAF1EE),
        hintStyle: TextStyle(color: foreground.withValues(alpha: .46), fontSize: 12, fontWeight: FontWeight.w500),
        labelStyle: TextStyle(color: foreground.withValues(alpha: .68), fontSize: 12, fontWeight: FontWeight.w600),
        border: fieldBorder,
        enabledBorder: fieldBorder,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(BenTokens.radiusMd),
          borderSide: const BorderSide(color: BenTokens.cyan, width: 1.3),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18, vertical: 11)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(BenTokens.radiusMd))),
          backgroundColor: const WidgetStatePropertyAll(BenTokens.cyan),
          foregroundColor: const WidgetStatePropertyAll(BenTokens.ink),
          elevation: const WidgetStatePropertyAll(0),
          textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 18, vertical: 11)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(BenTokens.radiusMd))),
          side: WidgetStatePropertyAll(BorderSide(color: BenTokens.cyan.withValues(alpha: .48))),
          foregroundColor: WidgetStatePropertyAll(dark ? BenTokens.cyan : BenTokens.cyanDeep),
          textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(0, 40)),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10, vertical: 8)),
          foregroundColor: WidgetStatePropertyAll(dark ? BenTokens.cyan : BenTokens.cyanDeep),
          textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: dark ? BenTokens.panel2 : const Color(0xFFEAF1EE),
        selectedColor: BenTokens.cyan.withValues(alpha: .16),
        side: BorderSide(color: outline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(99)),
        labelStyle: TextStyle(color: foreground, fontSize: 10, fontWeight: FontWeight.w700),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: BenTokens.cyan,
        foregroundColor: BenTokens.ink,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: dark ? BenTokens.panel : Colors.white,
        modalBackgroundColor: dark ? BenTokens.panel : Colors.white,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dark ? BenTokens.panel : Colors.white,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(color: foreground, fontSize: 16, fontWeight: FontWeight.w800),
        contentTextStyle: TextStyle(color: foreground.withValues(alpha: .78), fontSize: 12, fontWeight: FontWeight.w500),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: dark ? BenTokens.panel2 : BenTokens.ink,
        contentTextStyle: const TextStyle(color: BenTokens.white, fontSize: 12, fontWeight: FontWeight.w600),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: BenTokens.space4,
          vertical: BenTokens.space2,
        ),
        minVerticalPadding: BenTokens.space2,
        iconColor: BenTokens.cyan,
        textColor: foreground,
        selectedColor: BenTokens.cyanBright,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BenTokens.radiusMd),
        ),
        titleTextStyle: textTheme.titleMedium?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w700,
        ),
        subtitleTextStyle: textTheme.bodySmall?.copyWith(
          color: BenTokens.muted,
          height: 1.4,
        ),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: BenTokens.cyan,
      ),
      dividerTheme: DividerThemeData(
        color: outline,
        thickness: BenTokens.borderHairline,
        space: BenTokens.space4,
      ),
    );
  }
}
