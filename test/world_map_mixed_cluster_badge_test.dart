import 'package:benapp/features/world/domain/map_overlay_layout.dart';
import 'package:benapp/features/world/domain/world_map_cluster_projection.dart';
import 'package:benapp/features/world/presentation/widgets/world_map_mixed_cluster_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  WorldMapClusterComposition composition({
    int memories = 1,
    int events = 1,
  }) {
    return WorldMapClusterComposition.fromPoints<String>([
      if (memories > 0)
        WorldMapClusterPoint<String>(
          key: 'memory:1',
          kind: WorldMapOverlayKind.memory,
          value: 'memory',
          x: 100,
          y: 100,
          itemCount: memories,
        ),
      if (events > 0)
        WorldMapClusterPoint<String>(
          key: 'event:1',
          kind: WorldMapOverlayKind.communityEvent,
          value: 'event',
          x: 120,
          y: 100,
          itemCount: events,
        ),
    ]);
  }

  testWidgets('shows mixed composition and accessible cluster label', (
    tester,
  ) async {
    var tapCount = 0;
    var longPressCount = 0;
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: WorldMapMixedClusterBadge(
              composition: composition(),
              onTap: () => tapCount++,
              onLongPress: () => longPressCount++,
            ),
          ),
        ),
      ),
    );

    expect(find.text('2'), findsOneWidget);
    expect(find.text('KARMA KEŞİF'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Harita keşif kümesi: 1 anı, 1 etkinlik'),
      findsOneWidget,
    );

    await tester.tap(find.byType(WorldMapMixedClusterBadge));
    await tester.pump();
    expect(tapCount, 1);

    await tester.longPress(find.byType(WorldMapMixedClusterBadge));
    await tester.pump();
    expect(longPressCount, 1);

    semantics.dispose();
  });

  testWidgets('caps large counts and uses the simple discovery label', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: WorldMapMixedClusterBadge(
              composition: composition(memories: 100, events: 0),
              onTap: () {},
              onLongPress: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('99+'), findsOneWidget);
    expect(find.text('KEŞİF'), findsOneWidget);
  });
}
