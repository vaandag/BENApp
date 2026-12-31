import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../core/theme/app_tokens.dart';
import 'ben_mark.dart';
import 'ben_social_icons.dart';
import 'ben_top_bar_surface.dart';

enum BenSlidingTopBarItem {
  community,
  following,
  forYou,
  search,
  notifications,
}

/// Shared BEN selector. Its luminous thumb follows taps and direct horizontal
/// drags, then settles with a spring so navigation feels like one connected
/// physical control across the feed, search and notifications.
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

class _BenSlidingTopBarState extends State<BenSlidingTopBar>
    with TickerProviderStateMixin {
  static const double _lastIndex = 4;
  static const Duration _stretchDuration = Duration(milliseconds: 360);

  late final AnimationController _positionController =
      AnimationController.unbounded(
    vsync: this,
    value: widget.selectedItem.index.toDouble(),
  );

  late final AnimationController _stretchController = AnimationController(
    vsync: this,
    duration: _stretchDuration,
  );

  late final Animation<double> _stretch = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(begin: 1, end: 1.20).chain(
        CurveTween(curve: Curves.easeOutCubic),
      ),
      weight: 34,
    ),
    TweenSequenceItem(
      tween: Tween<double>(begin: 1.20, end: .96).chain(
        CurveTween(curve: Curves.easeOutBack),
      ),
      weight: 36,
    ),
    TweenSequenceItem(
      tween: Tween<double>(begin: .96, end: 1).chain(
        CurveTween(curve: Curves.easeOut),
      ),
      weight: 30,
    ),
  ]).animate(_stretchController);

  int _selectionRequest = 0;

  @override
  void didUpdateWidget(covariant BenSlidingTopBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedItem != widget.selectedItem) {
      _selectionRequest++;
      _positionController.stop();
      _positionController.value = widget.selectedItem.index.toDouble();
    }
  }

  @override
  void dispose() {
    _positionController.dispose();
    _stretchController.dispose();
    super.dispose();
  }

  Future<void> _animateTo(
    BenSlidingTopBarItem item, {
    double velocity = 0,
  }) async {
    final request = ++_selectionRequest;
    final target = item.index.toDouble();
    final current = _positionController.value;

    if ((current - target).abs() < .001) {
      widget.onSelected(item);
      return;
    }

    _stretchController.forward(from: 0);
    try {
      await _positionController.animateWith(
        SpringSimulation(
          const SpringDescription(
            mass: 1,
            stiffness: 440,
            damping: 27,
          ),
          current,
          target,
          velocity.clamp(-8.0, 8.0).toDouble(),
          tolerance: const Tolerance(
            distance: .001,
            velocity: .01,
          ),
        ),
      );
    } catch (_) {
      // A newer tap, drag or route update cancelled this animation.
      return;
    }

    if (!mounted || request != _selectionRequest) return;
    widget.onSelected(item);
  }

  void _onItemTap(BenSlidingTopBarItem item) {
    unawaited(_animateTo(item));
  }

  void _onDragUpdate(DragUpdateDetails details, double segmentWidth) {
    if (segmentWidth <= 0) return;
    _positionController.value = (_positionController.value +
            details.delta.dx / segmentWidth)
        .clamp(0.0, _lastIndex)
        .toDouble();
  }

  void _onDragEnd(DragEndDetails details, double segmentWidth) {
    if (segmentWidth <= 0) return;
    final velocity = details.velocity.pixelsPerSecond.dx / segmentWidth;
    final projected = (_positionController.value + velocity * .055)
        .clamp(0.0, _lastIndex)
        .toDouble();
    final target = projected.round().clamp(0, 4).toInt();
    unawaited(
      _animateTo(
        BenSlidingTopBarItem.values[target],
        velocity: velocity,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return BenTopBarSurface(
      padding: const EdgeInsets.symmetric(horizontal: 7),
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
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onHorizontalDragStart: (_) {
                      _selectionRequest++;
                      _positionController.stop();
                    },
                    onHorizontalDragUpdate: (details) =>
                        _onDragUpdate(details, segmentWidth),
                    onHorizontalDragEnd: (details) =>
                        _onDragEnd(details, segmentWidth),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: .035),
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: .045),
                              ),
                            ),
                          ),
                        ),
                        AnimatedBuilder(
                          animation: Listenable.merge([
                            _positionController,
                            _stretchController,
                          ]),
                          builder: (context, child) {
                            final width = segmentWidth * _stretch.value;
                            final maxLeft = constraints.maxWidth - width;
                            final left = (_positionController.value *
                                        segmentWidth +
                                    (segmentWidth - width) / 2)
                                .clamp(0.0, maxLeft)
                                .toDouble();

                            return Positioned(
                              left: left,
                              top: 1,
                              bottom: 1,
                              width: width,
                              child: child!,
                            );
                          },
                          child: const _BenSlidingThumb(),
                        ),
                        Row(
                          children: [
                            _segment(
                              item: BenSlidingTopBarItem.community,
                              label: 'Topluluk',
                              icon: Icons.groups_rounded,
                            ),
                            _segment(
                              item: BenSlidingTopBarItem.following,
                              label: 'Takipte',
                              icon: Icons.people_alt_rounded,
                            ),
                            _segment(
                              item: BenSlidingTopBarItem.forYou,
                              label: 'Sizin için',
                              icon: Icons.auto_awesome_rounded,
                            ),
                            _segment(
                              item: BenSlidingTopBarItem.search,
                              label: 'Ara',
                            ),
                            _segment(
                              item: BenSlidingTopBarItem.notifications,
                              label: 'Bildirimler',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _segment({
    required BenSlidingTopBarItem item,
    required String label,
    IconData? icon,
  }) {
    return Expanded(
      child: AnimatedBuilder(
        animation: _positionController,
        builder: (context, _) {
          final selected =
              _positionController.value.round().clamp(0, 4) == item.index;
          final color = selected
              ? BenTokens.white
              : BenTokens.white.withValues(alpha: .62);

          Widget content;
          switch (item) {
            case BenSlidingTopBarItem.community:
            case BenSlidingTopBarItem.following:
            case BenSlidingTopBarItem.forYou:
              content = Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 13, color: color),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        color: color,
                        fontSize: 8.5,
                        fontWeight:
                            selected ? FontWeight.w900 : FontWeight.w700,
                        letterSpacing: -.18,
                        height: 1,
                      ),
                    ),
                  ),
                ],
              );
              break;
            case BenSlidingTopBarItem.search:
              content = _iconWithLabel(
                icon: BENSearchIcon(
                  size: 17,
                  color: color,
                  accentColor: BenTokens.cyan,
                ),
                label: label,
                color: color,
              );
              break;
            case BenSlidingTopBarItem.notifications:
              content = _iconWithLabel(
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    BENNotificationIcon(
                      size: 17,
                      color: color,
                      accentColor: BenTokens.cyan,
                    ),
                    if (widget.unreadNotificationCount > 0)
                      Positioned(
                        right: -7,
                        top: -6,
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 12,
                            minHeight: 12,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 3,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: BenTokens.danger,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: BenTokens.night,
                              width: 1,
                            ),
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
                ),
                label: 'Bildirim',
                color: color,
              );
              break;
          }

          return Semantics(
            key: ValueKey('ben-topbar-${item.name}'),
            button: true,
            selected: selected,
            label: label,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => _onItemTap(item),
                borderRadius: BorderRadius.circular(12),
                splashColor: BenTokens.cyan.withValues(alpha: .12),
                highlightColor: BenTokens.cyan.withValues(alpha: .05),
                child: SizedBox.expand(
                  child: Center(child: content),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _iconWithLabel({
    required Widget icon,
    required String label,
    required Color color,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon,
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: color,
              fontSize: 7.5,
              height: 1,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

class _BenSlidingThumb extends StatelessWidget {
  const _BenSlidingThumb();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            BenTokens.cyan.withValues(alpha: .34),
            const Color(0xFF216FAD).withValues(alpha: .30),
            BenTokens.cyanBright.withValues(alpha: .16),
          ],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: BenTokens.cyanBright.withValues(alpha: .62),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: BenTokens.cyan.withValues(alpha: .24),
            blurRadius: 17,
            spreadRadius: 1,
            offset: const Offset(0, 2),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: .20),
            blurRadius: 7,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            top: 2,
            left: 9,
            right: 9,
            child: Container(
              height: 1.2,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.white.withValues(alpha: 0),
                    Colors.white.withValues(alpha: .50),
                    Colors.white.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 2,
            left: 10,
            right: 10,
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    BenTokens.cyanBright.withValues(alpha: 0),
                    BenTokens.cyanBright.withValues(alpha: .42),
                    BenTokens.cyanBright.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: 5,
            right: 6,
            child: Container(
              width: 3,
              height: 3,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: .78),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: BenTokens.cyanBright.withValues(alpha: .75),
                    blurRadius: 5,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
