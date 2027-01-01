import 'dart:ui';

import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// The only standard AppBar implementation allowed in BEN screens.
///
/// Keeps every ordinary route aligned to the same rounded glass capsule,
/// cyan edge, typography and icon language used by the BEN primary header.
/// Full-screen map/media experiences can still use BenTopBarSurface.
class BENAppBar extends AppBar {
  BENAppBar({
    Key? key,
    Widget? leading,
    bool automaticallyImplyLeading = true,
    Widget? title,
    List<Widget>? actions,
    Widget? flexibleSpace,
    PreferredSizeWidget? bottom,
    Color? backgroundColor,
    Color? foregroundColor,
    Color? surfaceTintColor,
    double? elevation,
    double? scrolledUnderElevation,
    Color? shadowColor,
    ShapeBorder? shape,
    IconThemeData? iconTheme,
    IconThemeData? actionsIconTheme,
    bool primary = true,
    bool? centerTitle,
    bool excludeHeaderSemantics = false,
    double? titleSpacing,
    double? toolbarHeight,
    double? leadingWidth,
    TextStyle? toolbarTextStyle,
    TextStyle? titleTextStyle,
    Clip? clipBehavior,
    EdgeInsetsGeometry? actionsPadding,
  }) : super(
          key: key,
          leading: leading,
          automaticallyImplyLeading: automaticallyImplyLeading,
          title: title,
          actions: actions,
          flexibleSpace: flexibleSpace ?? const _BENAppBarGlass(),
          bottom: bottom,
          backgroundColor: Colors.transparent,
          foregroundColor: BenTokens.white,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          shadowColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          iconTheme: iconTheme ??
              const IconThemeData(color: BenTokens.white, size: 21),
          actionsIconTheme: actionsIconTheme ??
              const IconThemeData(color: BenTokens.white, size: 21),
          primary: primary,
          centerTitle: false,
          excludeHeaderSemantics: excludeHeaderSemantics,
          titleSpacing: titleSpacing,
          toolbarHeight: 64,
          leadingWidth: leadingWidth,
          toolbarTextStyle: toolbarTextStyle,
          titleTextStyle: titleTextStyle ??
              const TextStyle(
                color: BenTokens.white,
                fontSize: 16,
                fontWeight: FontWeight.w900,
                letterSpacing: -.25,
              ),
          clipBehavior: Clip.antiAlias,
          actionsPadding: actionsPadding ?? EdgeInsets.zero,
        );
}

class _BENAppBarGlass extends StatelessWidget {
  const _BENAppBarGlass();

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [BenTokens.panel, BenTokens.navy, BenTokens.ink],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: BenTokens.cyan.withValues(alpha: .22),
              width: .8,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .16),
                blurRadius: 20,
                offset: const Offset(0, 6),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
