import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import 'ben_nav_icons.dart';

/// Bridge from secondary routes back to the persistent five-tab BEN shell.
class BENNavigationBridge {
  BENNavigationBridge._();

  static final ValueNotifier<int> selectedTab = ValueNotifier<int>(0);
  static VoidCallback? openCreate;

  static void select(int index) {
    selectedTab.value = index;
  }

  static void openComposer() {
    openCreate?.call();
  }
}

/// The single BEN five-item navigation shared by the main shell and pushed pages.
class BENSecondaryBottomNav extends StatelessWidget {
  final int activeIndex;
  final Future<void> Function(int index)? onSelect;
  final Future<void> Function()? onCreate;
  final int unreadMessages;

  const BENSecondaryBottomNav({
    super.key,
    this.activeIndex = -1,
    this.onSelect,
    this.onCreate,
    this.unreadMessages = 0,
  });

  Future<void> _select(BuildContext context, int index) async {
    if (onSelect != null) {
      await onSelect!(index);
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
    BENNavigationBridge.select(index);
  }

  Future<void> _create(BuildContext context) async {
    if (onCreate != null) {
      await onCreate!();
      return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
    BENNavigationBridge.openComposer();
  }

  Widget _item(
    BuildContext context,
    BENNavIconType type,
    String label,
    int index,
    int selectedTab,
  ) {
    final selected = selectedTab == index;
    final unread = index == 3 && unreadMessages > 0 ? unreadMessages : 0;
    final semanticsLabel = unread > 0
        ? '$label, $unread okunmamış mesaj'
        : label;

    void activate() {
      unawaited(_select(context, index));
    }

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: semanticsLabel,
        hint: selected ? 'Seçili sekme.' : '$label sekmesini açar.',
        onTap: activate,
        child: ExcludeSemantics(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: activate,
              borderRadius: BorderRadius.circular(18),
              child: SizedBox(
                height: 64,
                width: double.infinity,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedContainer(
                      duration: BenTokens.motionFast,
                      curve: BenTokens.motionCurve,
                      width: selected ? 48 : 42,
                      height: 32,
                      decoration: selected
                          ? BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  BenTokens.cyanDeep.withValues(alpha: .20),
                                  BenTokens.cyan.withValues(alpha: .13),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: BenTokens.cyan.withValues(alpha: .26),
                              ),
                            )
                          : null,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Center(
                            child: BENNavIcon(
                              type: type,
                              selected: selected,
                              size: 24,
                            ),
                          ),
                          if (unread > 0)
                            Positioned(
                              right: -5,
                              top: -4,
                              child: Container(
                                constraints: const BoxConstraints(
                                  minWidth: 15,
                                  minHeight: 15,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 3,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: BenTokens.danger,
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: BenTokens.night,
                                    width: 1.2,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  unread > 99 ? '99+' : '$unread',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 8,
                                    height: 1,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: selected
                            ? BenTokens.cyan
                            : BenTokens.white.withValues(alpha: .48),
                        fontWeight:
                            selected ? FontWeight.w900 : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _createItem(BuildContext context) {
    void activate() {
      unawaited(_create(context));
    }

    return Expanded(
      child: Semantics(
        button: true,
        label: 'Yeni anı oluştur',
        hint: 'Anı, Story veya canlı yayın oluşturma seçeneklerini açar.',
        onTap: activate,
        child: ExcludeSemantics(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: activate,
              borderRadius: BorderRadius.circular(20),
              child: SizedBox(
                height: 64,
                width: double.infinity,
                child: Center(
                  child: Ink(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          BenTokens.cyanSoft,
                          BenTokens.cyanBright,
                          BenTokens.cyanDeep,
                        ],
                      ),
                      border: Border.all(
                        color: BenTokens.cyanSoft.withValues(alpha: .72),
                        width: 1.2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: BenTokens.cyan.withValues(alpha: .32),
                          blurRadius: 22,
                          spreadRadius: 1.5,
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(alpha: .34),
                          blurRadius: 10,
                          offset: const Offset(0, 5),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.add_rounded,
                      color: BenTokens.ink,
                      size: 30,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: BENNavigationBridge.selectedTab,
      builder: (context, currentTab, _) {
        final selectedTab = activeIndex >= 0 ? activeIndex : currentTab;
        return SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(BenTokens.radiusXl),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                height: 70,
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      BenTokens.panel,
                      BenTokens.navy,
                      BenTokens.ink,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(BenTokens.radiusXl),
                  border: Border.all(
                    color: BenTokens.cyan.withValues(alpha: .14),
                    width: BenTokens.borderThin,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .26),
                      blurRadius: 30,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    _item(context, BENNavIconType.ben, 'BEN', 0, selectedTab),
                    _item(context, BENNavIconType.map, 'Harita', 1, selectedTab),
                    _createItem(context),
                    _item(
                      context,
                      BENNavIconType.messages,
                      'Mesajlar',
                      3,
                      selectedTab,
                    ),
                    _item(
                      context,
                      BENNavIconType.profile,
                      'Profil',
                      4,
                      selectedTab,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
