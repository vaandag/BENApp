import 'package:benapp/features/world/domain/world_map_viewport_cache.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WorldMapViewportSignature', () {
    test('normalizes latitude order and ignores sub-precision movement', () {
      final first = WorldMapViewportSignature.create(
        south: 41.10001,
        west: 28.90001,
        north: 41.50001,
        east: 29.40001,
      );
      final second = WorldMapViewportSignature.create(
        south: 41.50002,
        west: 28.90002,
        north: 41.10002,
        east: 29.40002,
      );

      expect(first, second);
    });

    test('changes when the visible viewport moves beyond its precision', () {
      final first = WorldMapViewportSignature.create(
        south: 41.100,
        west: 28.900,
        north: 41.500,
        east: 29.400,
      );
      final moved = WorldMapViewportSignature.create(
        south: 41.102,
        west: 28.900,
        north: 41.502,
        east: 29.400,
      );

      expect(moved, isNot(first));
    });

    test('preserves antimeridian-crossing longitude order', () {
      final signature = WorldMapViewportSignature.create(
        south: -10,
        west: 179.6,
        north: 10,
        east: -179.6,
      );

      expect(signature, '-10.0000:179.6000:10.0000:-179.6000');
    });

    test('rejects invalid coordinates and precision', () {
      expect(
        () => WorldMapViewportSignature.create(
          south: double.nan,
          west: 0,
          north: 1,
          east: 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => WorldMapViewportSignature.create(
          south: 0,
          west: 0,
          north: 91,
          east: 1,
        ),
        throwsArgumentError,
      );
      expect(
        () => WorldMapViewportSignature.create(
          south: 0,
          west: 0,
          north: 1,
          east: 1,
          decimalPlaces: 7,
        ),
        throwsArgumentError,
      );
    });
  });

  group('WorldMapViewportQueryCache', () {
    final now = DateTime.utc(2026, 12, 21, 12);

    test('reuses a successful matching viewport during its TTL', () {
      expect(
        WorldMapViewportQueryCache.canReuse(
          requestedSignature: '41:28:42:29',
          cachedSignature: '41:28:42:29',
          cachedAt: now.subtract(const Duration(seconds: 20)),
          now: now,
        ),
        isTrue,
      );
    });

    test('refreshes on movement, expiry, missing cache or future timestamp', () {
      bool canReuse({
        String requested = 'new',
        String cached = 'old',
        DateTime? cachedAt,
      }) =>
          WorldMapViewportQueryCache.canReuse(
            requestedSignature: requested,
            cachedSignature: cached,
            cachedAt: cachedAt,
            now: now,
          );

      expect(canReuse(requested: 'new', cached: 'old', cachedAt: now), isFalse);
      expect(
        canReuse(requested: 'same', cached: 'same',
            cachedAt: now.subtract(const Duration(seconds: 46))),
        isFalse,
      );
      expect(
        WorldMapViewportQueryCache.canReuse(
          requestedSignature: 'same',
          cachedSignature: 'same',
          cachedAt: now.subtract(const Duration(seconds: 45)),
          now: now,
        ),
        isFalse,
      );
      expect(canReuse(requested: 'same', cached: 'same'), isFalse);
      expect(
        canReuse(requested: 'same', cached: 'same',
            cachedAt: now.add(const Duration(seconds: 1))),
        isFalse,
      );
    });
  });
}
