import 'package:benapp/features/world/domain/map_overlay_layout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const viewport = WorldMapOverlayViewport(
    left: 0,
    top: 0,
    right: 420,
    bottom: 820,
  );

  group('WorldMapOverlayGeometry', () {
    test('keeps rendered pin footprints aligned with their tail geometry', () {
      expect(
        WorldMapOverlayGeometry.memoryPinHeight,
        WorldMapOverlayGeometry.memoryCardHeight +
            WorldMapOverlayGeometry.memoryTailHeight -
            4,
      );
      expect(
        WorldMapOverlayGeometry.featuredPlacePinHeight,
        WorldMapOverlayGeometry.featuredPlaceBodyHeight +
            WorldMapOverlayGeometry.featuredPlaceTailHeight -
            2,
      );
      expect(
        WorldMapOverlayGeometry.sponsoredPinHeight,
        WorldMapOverlayGeometry.sponsoredBodyHeight +
            WorldMapOverlayGeometry.sponsoredTailHeight -
            2,
      );
      expect(WorldMapOverlayGeometry.memoryPinWidth, 92);
      expect(WorldMapOverlayGeometry.featuredPlacePinWidth, 78);
      expect(WorldMapOverlayGeometry.sponsoredPinWidth, 64);
      expect(WorldMapOverlayGeometry.communityEventPinHeight, 72);
    });
  });

  group('WorldMapOverlayIdentity', () {
    test('keeps the same key when API member order changes', () {
      final forward = WorldMapOverlayIdentity.stableKey(
        'mixed',
        const ['memory:2', 'place:8', 'event:4'],
      );
      final reversed = WorldMapOverlayIdentity.stableKey(
        'mixed',
        const ['event:4', 'place:8', 'memory:2'],
      );
      expect(forward, 'mixed:event:4|memory:2|place:8');
      expect(reversed, forward);
    });

    test('qualifies event overlay keys by source when feeds reuse numeric IDs', () {
      final clanEvent = WorldMapOverlayIdentity.stableEventKey(
        const [('clan', '42')],
      );
      final worldEvent = WorldMapOverlayIdentity.stableEventKey(
        const [('world', '42')],
      );
      expect(clanEvent, 'event:clan:42');
      expect(worldEvent, 'event:world:42');
      expect(worldEvent, isNot(clanEvent));

      final forward = WorldMapOverlayIdentity.stableEventKey(
        const [('world', '42'), ('clan', '42')],
      );
      final reversed = WorldMapOverlayIdentity.stableEventKey(
        const [('clan', '42'), ('world', '42')],
      );
      expect(forward, reversed);
    });

    test('rejects empty event source or ID', () {
      expect(
        () => WorldMapOverlayIdentity.stableEventKey(const [('', '42')]),
        throwsArgumentError,
      );
      expect(
        () => WorldMapOverlayIdentity.stableEventKey(const [('world', '')]),
        throwsArgumentError,
      );
    });

    test('rejects empty identities instead of sharing an ambiguous key', () {
      expect(
        () => WorldMapOverlayIdentity.stableKey('memory', const []),
        throwsArgumentError,
      );
      expect(
        () => WorldMapOverlayIdentity.stableKey(' ', const ['memory:1']),
        throwsArgumentError,
      );
    });
  });

  group('WorldMapPinScalePolicy', () {
    test('scales pins gradually from city overview to street discovery', () {
      final zooms = <double>[13.5, 14, 15.5, 16, 17.5, 18, 19, 21];
      final scales = zooms
          .map(WorldMapPinScalePolicy.scaleForZoom)
          .toList(growable: false);

      expect(scales.first, .82);
      expect(scales[2], .94);
      expect(scales[4], 1.02);
      expect(scales.last, 1.05);
      for (var index = 1; index < scales.length; index++) {
        expect(scales[index], greaterThanOrEqualTo(scales[index - 1]));
      }
      expect(WorldMapPinScalePolicy.scaleForZoom(double.nan), .9);
    });

    test('keeps cluster radius at least as large as the visual pin footprint', () {
      final radius = WorldMapPinScalePolicy.clusterRadiusForFootprint(
        zoomRadius: 46,
        markerWidth: 92,
        markerHeight: 118,
      );
      expect(radius, closeTo(74.08, .001));

      expect(
        WorldMapPinScalePolicy.clusterRadiusForFootprint(
          zoomRadius: 90,
          markerWidth: 64,
          markerHeight: 76,
        ),
        90,
      );
      expect(
        WorldMapPinScalePolicy.clusterRadiusForFootprint(
          zoomRadius: 200,
          markerWidth: 64,
          markerHeight: 76,
        ),
        108,
      );
    });

    test('rejects invalid pin footprints', () {
      expect(
        () => WorldMapPinScalePolicy.clusterRadiusForFootprint(
          zoomRadius: 46,
          markerWidth: 0,
          markerHeight: 118,
        ),
        throwsArgumentError,
      );
    });
  });

  group('WorldMapOverlayLayout', () {
    test('keeps the highest-priority layer at its geographic anchor', () {
      const input = [
        WorldMapOverlayCandidate<String>(
          key: 'memory:1',
          kind: WorldMapOverlayKind.memory,
          value: 'memory',
          anchorX: 180,
          anchorY: 220,
          width: 92,
          height: 106,
          priority: 100,
        ),
        WorldMapOverlayCandidate<String>(
          key: 'sponsored:1',
          kind: WorldMapOverlayKind.sponsored,
          value: 'ad',
          anchorX: 180,
          anchorY: 220,
          width: 64,
          height: 72,
          priority: 90,
        ),
      ];

      final result = WorldMapOverlayLayout.layout(input, viewport: viewport);

      expect(result, hasLength(2));
      final memory = result.singleWhere(
        (item) => item.candidate.value == 'memory',
      );
      final ad = result.singleWhere((item) => item.candidate.value == 'ad');
      expect(memory.centerX, 180);
      expect(memory.centerY, 220);
      expect(ad.isDisplaced, isTrue);
      expect(ad.hasCollision, isFalse);
    });

    test('places different layer kinds without overlapping when space exists', () {
      const input = [
        WorldMapOverlayCandidate<String>(
          key: 'ad:a',
          kind: WorldMapOverlayKind.sponsored,
          value: 'ad',
          anchorX: 200,
          anchorY: 200,
          width: 64,
          height: 72,
          priority: 90,
        ),
        WorldMapOverlayCandidate<String>(
          key: 'event:a',
          kind: WorldMapOverlayKind.communityEvent,
          value: 'event',
          anchorX: 200,
          anchorY: 200,
          width: 58,
          height: 62,
          priority: 70,
        ),
        WorldMapOverlayCandidate<String>(
          key: 'density:a',
          kind: WorldMapOverlayKind.density,
          value: 'density',
          anchorX: 200,
          anchorY: 200,
          width: 72,
          height: 72,
          priority: 20,
        ),
      ];

      final result = WorldMapOverlayLayout.layout(input, viewport: viewport);
      expect(result, hasLength(3));
      expect(result.every((item) => !item.hasCollision), isTrue);

      for (var first = 0; first < result.length; first++) {
        for (var second = first + 1; second < result.length; second++) {
          final a = result[first];
          final b = result[second];
          final overlapsX = (a.centerX - b.centerX).abs() <
              (a.width + b.width) / 2 + 10;
          final overlapsY = (a.centerY - b.centerY).abs() <
              (a.height + b.height) / 2 + 10;
          expect(overlapsX && overlapsY, isFalse);
        }
      }
    });

    test('places a bottom-center marker tip exactly on its geographic anchor', () {
      const pin = WorldMapOverlayCandidate<String>(
        key: 'memory:pin',
        kind: WorldMapOverlayKind.memory,
        value: 'pin',
        anchorX: 190,
        anchorY: 230,
        width: 44,
        height: 80,
        priority: 100,
        anchor: WorldMapOverlayAnchor.bottomCenter,
      );

      final placement = WorldMapOverlayLayout.layout(
        const [pin],
        viewport: viewport,
      ).single;

      expect(placement.centerX, 190);
      expect(placement.centerY, 190);
      expect(placement.renderedAnchorX, 190);
      expect(placement.renderedAnchorY, 230);
      expect(placement.isDisplaced, isFalse);
    });

    test('tracks the rendered pin tip when a collision displaces the marker', () {
      const input = [
        WorldMapOverlayCandidate<String>(
          key: 'memory:fixed',
          kind: WorldMapOverlayKind.memory,
          value: 'fixed',
          anchorX: 210,
          anchorY: 300,
          width: 70,
          height: 70,
          priority: 100,
        ),
        WorldMapOverlayCandidate<String>(
          key: 'place:pin',
          kind: WorldMapOverlayKind.place,
          value: 'pin',
          anchorX: 210,
          anchorY: 300,
          width: 54,
          height: 88,
          priority: 80,
          anchor: WorldMapOverlayAnchor.bottomCenter,
        ),
      ];

      final result = WorldMapOverlayLayout.layout(input, viewport: viewport);
      final pin = result.singleWhere((item) => item.candidate.value == 'pin');

      expect(pin.isDisplaced, isTrue);
      expect(
        pin.renderedAnchorX == pin.anchorX &&
            pin.renderedAnchorY == pin.anchorY,
        isFalse,
      );
    });

    test('finds collisions across negative and positive screen-cell edges', () {
      const candidates = [
        WorldMapOverlayCandidate<String>(
          key: 'west',
          kind: WorldMapOverlayKind.memory,
          value: 'west',
          anchorX: -1,
          anchorY: 200,
          width: 80,
          height: 80,
          priority: 100,
          maxDisplacement: 0,
        ),
        WorldMapOverlayCandidate<String>(
          key: 'east',
          kind: WorldMapOverlayKind.density,
          value: 'east',
          anchorX: 88,
          anchorY: 200,
          width: 80,
          height: 80,
          priority: 10,
          maxDisplacement: 0,
        ),
      ];

      final result = WorldMapOverlayLayout.layout(
        candidates,
        viewport: const WorldMapOverlayViewport(
          left: -200,
          top: 0,
          right: 420,
          bottom: 820,
        ),
        spacing: 10,
      );

      expect(result, hasLength(2));
      expect(result.first.hasCollision, isFalse);
      expect(result.last.hasCollision, isTrue);
      expect(result.first.centerX, -1);
      expect(result.last.centerX, 88);
    });

    test('keeps separated high-density viewport overlays at their anchors', () {
      final candidates = List.generate(
        240,
        (index) => WorldMapOverlayCandidate<int>(
          key: 'density:$index',
          kind: WorldMapOverlayKind.density,
          value: index,
          anchorX: 70 + (index % 4) * 100,
          anchorY: 80 + (index ~/ 4) * 120,
          width: 58,
          height: 58,
          priority: 15,
          maxDisplacement: 144,
        ),
      );

      final result = WorldMapOverlayLayout.layout(
        candidates,
        viewport: const WorldMapOverlayViewport(
          left: 0,
          top: 0,
          right: 420,
          bottom: 8200,
        ),
      );

      expect(result, hasLength(240));
      expect(result.every((placement) => !placement.hasCollision), isTrue);
      for (final placement in result) {
        expect(placement.centerX, placement.candidate.anchorX);
        expect(placement.centerY, placement.candidate.anchorY);
      }
    });

    test('keeps every candidate when the viewport is saturated', () {
      const input = [
        WorldMapOverlayCandidate<int>(
          key: 'a',
          kind: WorldMapOverlayKind.memory,
          value: 1,
          anchorX: 100,
          anchorY: 100,
          width: 80,
          height: 80,
          priority: 10,
          maxDisplacement: 0,
        ),
        WorldMapOverlayCandidate<int>(
          key: 'b',
          kind: WorldMapOverlayKind.sponsored,
          value: 2,
          anchorX: 100,
          anchorY: 100,
          width: 80,
          height: 80,
          priority: 5,
          maxDisplacement: 0,
        ),
      ];

      final result = WorldMapOverlayLayout.layout(input, viewport: viewport);
      expect(result.map((item) => item.candidate.value), [1, 2]);
      expect(result.last.hasCollision, isTrue);
    });

    test('uses stable priority and key order for deterministic placement', () {
      const first = WorldMapOverlayCandidate<String>(
        key: 'b',
        kind: WorldMapOverlayKind.custom,
        value: 'b',
        anchorX: 210,
        anchorY: 300,
        width: 50,
        height: 50,
        priority: 1,
      );
      const second = WorldMapOverlayCandidate<String>(
        key: 'a',
        kind: WorldMapOverlayKind.custom,
        value: 'a',
        anchorX: 210,
        anchorY: 300,
        width: 50,
        height: 50,
        priority: 1,
      );

      final left = WorldMapOverlayLayout.layout(
        [first, second],
        viewport: viewport,
      );
      final right = WorldMapOverlayLayout.layout(
        [second, first],
        viewport: viewport,
      );

      Map<String, (double, double)> positions(
        List<WorldMapOverlayPlacement<String>> placements,
      ) => {
        for (final placement in placements)
          placement.candidate.key: (placement.centerX, placement.centerY),
      };

      expect(positions(left), positions(right));
    });

    test('clamps displaced markers inside the safe viewport', () {
      const input = [
        WorldMapOverlayCandidate<String>(
          key: 'edge',
          kind: WorldMapOverlayKind.memory,
          value: 'edge',
          anchorX: 2,
          anchorY: 2,
          width: 80,
          height: 80,
          priority: 10,
        ),
      ];

      final result = WorldMapOverlayLayout.layout(
        input,
        viewport: const WorldMapOverlayViewport(
          left: 20,
          top: 30,
          right: 400,
          bottom: 780,
        ),
      );

      expect(result.single.centerX, greaterThanOrEqualTo(60));
      expect(result.single.centerY, greaterThanOrEqualTo(70));
    });

    test('rejects invalid dimensions and viewport bounds', () {
      expect(
        () => WorldMapOverlayLayout.layout(
          const [
            WorldMapOverlayCandidate<String>(
              key: 'bad',
              kind: WorldMapOverlayKind.custom,
              value: 'bad',
              anchorX: 10,
              anchorY: 10,
              width: 0,
              height: 20,
              priority: 1,
            ),
          ],
          viewport: viewport,
        ),
        throwsArgumentError,
      );
      expect(
        () => WorldMapOverlayLayout.layout(
          const [],
          viewport: const WorldMapOverlayViewport(
            left: 0,
            top: 0,
            right: 0,
            bottom: 800,
          ),
        ),
        throwsArgumentError,
      );
    });
  });
}
