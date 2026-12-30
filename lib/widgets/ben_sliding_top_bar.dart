import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import 'ben_mark.dart';
import 'ben_social_icons.dart';

enum BenSlidingTopBarItem {
  community,
  following,
  forYou,
  search,
  notifications,
}

/// The shared animated BEN header used by the feed, search and notifications.
///
/// A single glass indicator glides between all five destinations so the header
/// feels like one connected control rather than five independent buttons.
class BenSlidingTopBar extends StatefulWidget {
  final BenSlidingTopBarItem selectedItem;
  final ValueChanged<BenSlidingTopBarItem> onSelected;
  final int unreadNotificationCount;
  final VoidCallback? onBack;

  const BenSlidingTopBar({
    super.key,
    required this.selectedItem,
    required this.onSelected,
    this.unreadNotificationCount = 0,
    this.onBack,
  });

  @override
  State<BenSlidingTopBar> createState() => _BenSlidingTopBarState();
}

class _BenSlidingTopBarState extends State<BenSlidingTopBar> {
  static const Duration _selectionDuration = Duration(milliseconds: 280);

  late BenSlidingTopBarItem _displayedItem = widget.selectedItem;
  int _selectionRequest = 0;

  @override
  void didUpdateWidget(covariant BenSlidingTopBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedItem != widget.selectedItem) {
      _selectionRequest++;
      _displayedItem = widget.selectedItem;
    }
  }

  void _onItemTap(BenSlidingTopBarItem item) {
    final request = ++_selectionRequest;
    if (_displayedItem == item) {
      widget.onSelected(item);
      return;
    }

    setState(() => _displayedItem = item);
    unawaited(Future<void>.delayed(_selectionDuration, () {
      if (!mounted || request != _selectionRequest || _displayedItem != item) {
        return;
      }
      widget.onSelected(item);
    }));
  }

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
            height: 58,
            padding: const EdgeInsets.symmetric(horizontal: 7),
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
            child: Row(
              children: [
                SizedBox(
                  width: 40,
                  height: 44,
                  child: widget.onBack == null
                      ? const Center(
                          child: SizedBox(
                            width: 38,
                            height: 38,
                            child: BENHeaderLogo(),
                          ),
                        )
                      : IconButton(
                          tooltip: 'Geri',
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          onPressed: widget.onBack,
                          icon: const Icon(
                            Icons.arrow_back_rounded,
                            color: BenTokens.white,
                            size: 21,
                          ),
                        ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final segmentWidth = constraints.maxWidth / 5;
                      return SizedBox(
                        height: 40,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            AnimatedPositioned(
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeInOutCubic,
                              left: segmentWidth * _displayedItem.index,
                              top: 2,
                              bottom: 2,
                              width: segmentWidth,
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        BenTokens.cyan.withValues(alpha: .24),
                                        BenTokens.cyan.withValues(alpha: .09),
                                      ],
                                    ),
                                    borderRadius: BorderRadius.circular(11),
                                    border: Border.all(
                                      color: BenTokens.cyan.withValues(alpha: .42),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: BenTokens.cyan.withValues(alpha: .12),
                                        blurRadius: 11,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                _segment(
                                  item: BenSlidingTopBarItem.community,
                                  label: 'Topluluk',
                                ),
                                _segment(
                                  item: BenSlidingTopBarItem.following,
                                  label: 'Takipte',
                                ),
                                _segment(
                                  item: BenSlidingTopBarItem.forYou,
                                  label: 'Sizin için',
                                ),
                                _segment(
                                  item: BenSlidingTopBarItem.search,
                                  label: 'Ara',
                                ),
                                _segment(
                                  item: BenSlidingTopBarItem.notifications,
                                  label: widget.unreadNotificationCount > 0
                                      ? 'Bildirimler, ${widget.unreadNotificationCount} okunmamış'
                                      : 'Bildirimler',
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _segment({
    required BenSlidingTopBarItem item,
    required String label,
  }) {
    final selected = _displayedItem == item;

    Widget content;
    switch (item) {
      case BenSlidingTopBarItem.community:
      case BenSlidingTopBarItem.following:
      case BenSlidingTopBarItem.forYou:
        final text = switch (item) {
          BenSlidingTopBarItem.community => 'Topluluk',
          BenSlidingTopBarItem.following => 'Takipte',
          _ => 'Sizin için',
        };
        content = FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            text,
            maxLines: 1,
            style: TextStyle(
              color: selected
                  ? BenTokens.white
                  : BenTokens.white.withValues(alpha: .58),
              fontSize: 9.5,
              fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
              letterSpacing: -.28,
            ),
          ),
        );
        break;
      case BenSlidingTopBarItem.search:
        content = BENSearchIcon(
          size: 19,
          color: selected
              ? BenTokens.white
              : BenTokens.white.withValues(alpha: .60),
          accentColor: BenTokens.cyan,
        );
        break;
      case BenSlidingTopBarItem.notifications:
        content = Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            BENNotificationIcon(
              size: 19,
              color: selected
                  ? BenTokens.white
                  : BenTokens.white.withValues(alpha: .60),
              accentColor: BenTokens.cyan,
            ),
            if (widget.unreadNotificationCount > 0)
              Positioned(
                right: -7,
                top: -6,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 12, minHeight: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                  decoration: BoxDecoration(
                    color: BenTokens.danger,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: BenTokens.night, width: 1),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    widget.unreadNotificationCount > 99
                        ? '99+'
                        : '${widget.unreadNotificationCount}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 7,
                      height: 1,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
          ],
        );
        break;
    }

    return Expanded(
      child: Semantics(
        key: ValueKey('ben-topbar-${item.name}'),
        button: true,
        selected: selected,
        label: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _onItemTap(item),
            borderRadius: BorderRadius.circular(11),
            splashColor: BenTokens.cyan.withValues(alpha: .12),
            highlightColor: BenTokens.cyan.withValues(alpha: .05),
            child: SizedBox.expand(
              child: Center(child: content),
            ),
          ),
        ),
      ),
    );
  }
}
