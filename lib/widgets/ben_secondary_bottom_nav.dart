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

/// The same BEN five-item navigation used by the main shell, for pushed pages.
class BENSecondaryBottomNav extends StatelessWidget {
  final int activeIndex;
  final Future<void> Function(int index)? onSelect;
  final Future<void> Function()? onCreate;
  const BENSecondaryBottomNav({super.key, this.activeIndex = -1, this.onSelect, this.onCreate});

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

    void activate() {
      _select(context, index);
    }

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        hint: selected ? 'Seçili sekme.' : '$label sekmesini açar.',
        onTap: activate,
        child: ExcludeSemantics(
          child: InkWell(
            onTap: activate,
            borderRadius: BorderRadius.circular(16),
            child: SizedBox(
              height: 64,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 170),
                    width: selected ? 46 : 40,
                    height: 30,
                    decoration: selected
                        ? BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                BenTokens.cyan.withValues(alpha: .18),
                                BenTokens.cyan.withValues(alpha: .12),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: BenTokens.cyan.withValues(alpha: .28),
                            ),
                          )
                        : null,
                    child: Center(
                      child: BENNavIcon(
                        type: type,
                        selected: selected,
                        size: 23,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight:
                          selected ? FontWeight.w900 : FontWeight.w600,
                      color: selected
                          ? BenTokens.cyanBright
                          : BenTokens.muted.withValues(alpha: .72),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _createItem(BuildContext context) {
    void activate() {
      _create(context);
    }

    return Expanded(
      child: Center(
        child: Semantics(
          button: true,
          label: 'Yeni anı oluştur',
          hint: 'Anı, Story veya canlı yayın oluşturma seçeneklerini açar.',
          onTap: activate,
          child: ExcludeSemantics(
            child: GestureDetector(
              onTap: activate,
              child: Container(
                width: 49,
                height: 49,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      BenTokens.cyanBright,
                      BenTokens.cyan,
                      BenTokens.cyanDeep,
                    ],
                  ),
                  border: Border.all(
                    color: BenTokens.cyanSoft.withValues(alpha: .62),
                    width: 1.1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: BenTokens.cyanShadow,
                      blurRadius: 18,
                      spreadRadius: 1,
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: .34),
                      blurRadius: 9,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.add_rounded,
                  color: BenTokens.ink,
                  size: 29,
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
            child: Container(
              height: 70,
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [BenTokens.panel2, BenTokens.navy, BenTokens.ink],
                ),
                borderRadius: BorderRadius.circular(BenTokens.radiusXl),
                border: Border.all(color: BenTokens.cyan.withValues(alpha: .24)),
                boxShadow: [
                  BoxShadow(color: BenTokens.cyan.withValues(alpha: .09), blurRadius: 22, offset: const Offset(-5, 4)),
                  BoxShadow(color: BenTokens.cyan.withValues(alpha: .10), blurRadius: 22, offset: const Offset(5, -3)),
                  const BoxShadow(color: Colors.black38, blurRadius: 26, offset: Offset(0, 8)),
                ],
              ),
              child: Row(
                children: [
                  _item(context, BENNavIconType.ben, 'BEN', 0, selectedTab),
                  _item(context, BENNavIconType.map, 'Harita', 1, selectedTab),
                  _createItem(context),
                  _item(context, BENNavIconType.messages, 'Mesajlar', 3, selectedTab),
                  _item(context, BENNavIconType.profile, 'Profil', 4, selectedTab),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
