import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import 'ben_secondary_bottom_nav.dart';

/// Shared page shell for ordinary BEN destinations.
///
/// Prefer this over a raw Scaffold when creating a new page. It centralizes
/// the BEN background, standard header slot and persistent five-tab
/// navigation, while still allowing intentional full-screen exceptions.
class BENPageScaffold extends StatelessWidget {
  final Widget body;
  final PreferredSizeWidget? appBar;
  final Widget? bottomNavigationBar;
  final bool showBottomNavigation;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final Color? backgroundColor;
  final bool extendBody;
  final bool extendBodyBehindAppBar;
  final bool? resizeToAvoidBottomInset;
  final Widget? drawer;

  const BENPageScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.bottomNavigationBar,
    this.showBottomNavigation = true,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.backgroundColor,
    this.extendBody = false,
    this.extendBodyBehindAppBar = false,
    this.resizeToAvoidBottomInset,
    this.drawer,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: backgroundColor ?? BenTokens.night,
      appBar: appBar,
      body: body,
      bottomNavigationBar: bottomNavigationBar ??
          (showBottomNavigation ? const BENSecondaryBottomNav() : null),
      floatingActionButton: floatingActionButton,
      floatingActionButtonLocation: floatingActionButtonLocation,
      extendBody: extendBody,
      extendBodyBehindAppBar: extendBodyBehindAppBar,
      resizeToAvoidBottomInset: resizeToAvoidBottomInset,
      drawer: drawer,
    );
  }
}
