import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../domain/map_overlay_layout.dart';
import '../../domain/world_map_cluster_projection.dart';

/// A compact, accessible badge for mixed BEN World map clusters.
///
/// This widget owns only visual presentation and gestures. Cluster membership,
/// projection and navigation remain with the map screen and domain policies.
class WorldMapMixedClusterBadge extends StatelessWidget {
  const WorldMapMixedClusterBadge({
    super.key,
    required this.composition,
    required this.onTap,
    required this.onLongPress,
  });

  final WorldMapClusterComposition composition;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: 'Harita keşif kümesi: ${composition.accessibilityLabel}',
        hint: 'Yayılmış içerikleri haritada yakınlaştırır. Basılı tutarak tüm içerikleri listele.',
        onTap: onTap,
        child: ExcludeSemantics(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onTap,
              onLongPress: onLongPress,
              child: SizedBox(
                width: 74,
                height: 84,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: CustomPaint(
                        painter:
                            _WorldMapClusterCompositionRingPainter(composition),
                        child: Center(
                          child: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: const Color(0xF20B171D),
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: BenTokens.cyan.withValues(alpha: .2),
                                  blurRadius: 14,
                                  spreadRadius: .4,
                                ),
                              ],
                            ),
                            child: Center(
                              child: Text(
                                composition.totalCount > 99
                                    ? '99+'
                                    : '${composition.totalCount}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      constraints: const BoxConstraints(maxWidth: 74),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xE90A171D),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: BenTokens.cyan.withValues(alpha: .42),
                        ),
                      ),
                      child: Text(
                        composition.isMixed ? 'KARMA KEŞİF' : 'KEŞİF',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: BenTokens.cyan,
                          fontSize: 7,
                          letterSpacing: .55,
                          fontWeight: FontWeight.w900,
                        ),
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

/// Paints a proportional ring for the organic layers in a mixed cluster.
class _WorldMapClusterCompositionRingPainter extends CustomPainter {
  const _WorldMapClusterCompositionRingPainter(this.composition);

  final WorldMapClusterComposition composition;

  @override
  void paint(Canvas canvas, Size size) {
    final sections = <(int, Color)>[
      (composition.countFor(WorldMapOverlayKind.memory), BenTokens.cyan),
      (
        composition.countFor(WorldMapOverlayKind.communityEvent),
        const Color(0xFF8FDDF4),
      ),
      (
        composition.countFor(WorldMapOverlayKind.place),
        const Color(0xFFB6A1FF),
      ),
      (
        composition.countFor(WorldMapOverlayKind.custom),
        const Color(0xFFB9C6CD),
      ),
    ].where((section) => section.$1 > 0).toList(growable: false);

    final total = sections.fold<int>(0, (sum, section) => sum + section.$1);
    if (total < 1) return;

    final rect = Rect.fromLTWH(
      3,
      3,
      math.max(0, size.width - 6).toDouble(),
      math.max(0, size.height - 6).toDouble(),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    const gap = .075;
    final availableSweep = math.pi * 2 - gap * sections.length;
    var startAngle = -math.pi / 2;
    for (final section in sections) {
      final sweep = availableSweep * section.$1 / total;
      paint.color = section.$2;
      canvas.drawArc(rect, startAngle, sweep, false, paint);
      startAngle += sweep + gap;
    }
  }

  @override
  bool shouldRepaint(
    covariant _WorldMapClusterCompositionRingPainter oldDelegate,
  ) =>
      WorldMapOverlayKind.values.any(
        (kind) =>
            oldDelegate.composition.countFor(kind) !=
            composition.countFor(kind),
      );
}
