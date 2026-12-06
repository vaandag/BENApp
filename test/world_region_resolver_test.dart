import 'dart:async';

import 'package:benapp/features/world/domain/world_location.dart';
import 'package:benapp/features/world/domain/world_region_resolver.dart';
import 'package:benapp/features/world/domain/world_repository_contract.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeWorldRepository implements WorldRepositoryContract {
  final List<({double latitude, double longitude})> requests = [];
  final List<Completer<WorldRegion>> pending = [];
  bool completeImmediately = true;

  @override
  Future<WorldRegion> resolveRegion(double latitude, double longitude) {
    requests.add((latitude: latitude, longitude: longitude));
    if (completeImmediately) {
      return Future.value(WorldRegion(
        region: 'Test Bölgesi',
        country: 'TR',
        latitude: latitude,
        longitude: longitude,
      ));
    }
    final completer = Completer<WorldRegion>();
    pending.add(completer);
    return completer.future;
  }

  @override
  Future<RegionalRoom> getOrCreateRegionalRoom(
    double latitude,
    double longitude,
  ) async =>
      const RegionalRoom(id: 1, slug: 'test', name: 'Test', country: 'TR');
}

Future<void> _settleTimers() =>
    Future<void>.delayed(const Duration(milliseconds: 12));

WorldRegion _region(String name) => WorldRegion(
      region: name,
      country: 'TR',
      latitude: 41,
      longitude: 29,
    );

void main() {
  group('WorldRegionResolver', () {
    test('debounces rapid camera movement and resolves only the final region', () async {
      final repository = _FakeWorldRepository();
      final resolved = <WorldRegion>[];
      final resolver = WorldRegionResolver(
        repository: repository,
        debounce: const Duration(milliseconds: 2),
        onResolved: resolved.add,
      );
      addTearDown(resolver.dispose);

      resolver.onCameraIdle(latitude: 41.001, longitude: 28.991);
      resolver.onCameraIdle(latitude: 41.012, longitude: 29.012);
      resolver.onCameraIdle(latitude: 41.018, longitude: 29.018);
      await _settleTimers();

      expect(repository.requests, hasLength(1));
      expect(repository.requests.single.latitude, 41.018);
      expect(repository.requests.single.longitude, 29.018);
      expect(resolved.single.region, 'Test Bölgesi');
    });

    test('same resolved 0.01-degree bucket does not issue duplicate lookup', () async {
      final repository = _FakeWorldRepository();
      final resolver = WorldRegionResolver(
        repository: repository,
        debounce: const Duration(milliseconds: 1),
        onResolved: (_) {},
      );
      addTearDown(resolver.dispose);

      resolver.onCameraIdle(latitude: 41.011, longitude: 29.011);
      await _settleTimers();
      resolver.onCameraIdle(latitude: 41.012, longitude: 29.012);
      await _settleTimers();

      expect(repository.requests, hasLength(1));
    });

    test('a newer camera region invalidates a late older response', () async {
      final repository = _FakeWorldRepository()..completeImmediately = false;
      final resolved = <String>[];
      final resolver = WorldRegionResolver(
        repository: repository,
        debounce: const Duration(milliseconds: 1),
        onResolved: (region) => resolved.add(region.region),
      );
      addTearDown(resolver.dispose);

      resolver.onCameraIdle(latitude: 41.01, longitude: 29.01);
      await _settleTimers();
      expect(repository.requests, hasLength(1));

      resolver.onCameraIdle(latitude: 40.99, longitude: 29.02);
      await _settleTimers();
      expect(repository.requests, hasLength(2));

      repository.pending[1].complete(_region('Yeni Bölge'));
      await Future<void>.delayed(Duration.zero);
      repository.pending[0].complete(_region('Eski Bölge'));
      await Future<void>.delayed(Duration.zero);

      expect(resolved, ['Yeni Bölge']);
    });

    test('invalid coordinates and disposed resolver never call World API', () async {
      final repository = _FakeWorldRepository();
      final resolver = WorldRegionResolver(
        repository: repository,
        debounce: const Duration(milliseconds: 1),
        onResolved: (_) {},
      );

      resolver.onCameraIdle(latitude: double.nan, longitude: 29);
      resolver.onCameraIdle(latitude: 91, longitude: 29);
      await _settleTimers();
      resolver.dispose();
      resolver.onCameraIdle(latitude: 41, longitude: 29);
      await _settleTimers();

      expect(repository.requests, isEmpty);
    });

    test('failed lookup may retry on the next camera idle', () async {
      final repository = _FakeWorldRepository()..completeImmediately = false;
      final resolver = WorldRegionResolver(
        repository: repository,
        debounce: const Duration(milliseconds: 1),
        onResolved: (_) {},
      );
      addTearDown(resolver.dispose);

      resolver.onCameraIdle(latitude: 41.01, longitude: 29.01);
      await _settleTimers();
      repository.pending.first.completeError(StateError('network'));
      await Future<void>.delayed(Duration.zero);

      resolver.onCameraIdle(latitude: 41.01, longitude: 29.01);
      await _settleTimers();
      expect(repository.requests, hasLength(2));
    });
  });

    test('same pending bucket keeps the latest exact camera coordinate', () async {
      final repository = _FakeWorldRepository();
      final resolver = WorldRegionResolver(
        repository: repository,
        debounce: const Duration(milliseconds: 2),
        onResolved: (_) {},
      );
      addTearDown(resolver.dispose);

      resolver.onCameraIdle(latitude: 41.0111, longitude: 29.0111);
      resolver.onCameraIdle(latitude: 41.0122, longitude: 29.0122);
      await _settleTimers();

      expect(repository.requests, hasLength(1));
      expect(repository.requests.single.latitude, 41.0122);
      expect(repository.requests.single.longitude, 29.0122);
    });

    test('out-of-range longitude invalidates a pending lookup', () async {
      final repository = _FakeWorldRepository();
      final resolver = WorldRegionResolver(
        repository: repository,
        debounce: const Duration(milliseconds: 3),
        onResolved: (_) {},
      );
      addTearDown(resolver.dispose);

      resolver.onCameraIdle(latitude: 41.01, longitude: 29.01);
      resolver.onCameraIdle(latitude: 41.01, longitude: 181);
      await _settleTimers();

      expect(repository.requests, isEmpty);
    });
  });
