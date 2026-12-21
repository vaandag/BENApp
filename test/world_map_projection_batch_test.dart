import 'package:benapp/features/world/domain/world_map_projection_batch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WorldMapProjectionBatch', () {
    test('uses a smaller workload during camera motion', () {
      expect(WorldMapProjectionBatch.gestureProjectionLimit, 96);
      expect(WorldMapProjectionBatch.settledViewportProjectionLimit, 300);
      expect(
        WorldMapProjectionBatch.gestureProjectionLimit,
        lessThan(WorldMapProjectionBatch.settledViewportProjectionLimit),
      );
    });

    test('preserves input order while limiting concurrent projections', () async {
      var active = 0;
      var maximumActive = 0;
      final values = List<int>.generate(101, (index) => index);

      final results = await WorldMapProjectionBatch.project<int, int>(
        values,
        (value) async {
          active++;
          if (active > maximumActive) maximumActive = active;
          await Future<void>.delayed(Duration.zero);
          active--;
          return value * 2;
        },
      );

      expect(results, List<int?>.generate(101, (index) => index * 2));
      expect(maximumActive, lessThanOrEqualTo(
        WorldMapProjectionBatch.defaultBatchSize,
      ));
      expect(maximumActive, greaterThan(1));
      expect(active, 0);
    });

    test('enforces one global concurrency limit across simultaneous layers', () async {
      var active = 0;
      var maximumActive = 0;

      Future<List<int?>> runLayer(int offset) =>
          WorldMapProjectionBatch.project<int, int>(
            List<int>.generate(96, (index) => index + offset),
            (value) async {
              active++;
              if (active > maximumActive) maximumActive = active;
              await Future<void>.delayed(Duration.zero);
              active--;
              return value;
            },
          );

      final results = await Future.wait([runLayer(0), runLayer(1000)]);

      expect(results.first, List<int?>.generate(96, (index) => index));
      expect(results.last, List<int?>.generate(96, (index) => index + 1000));
      expect(maximumActive, lessThanOrEqualTo(
        WorldMapProjectionBatch.defaultBatchSize,
      ));
      expect(active, 0);
    });

    test('isolates a failed projection and continues with later points', () async {
      final results = await WorldMapProjectionBatch.project<int, String>(
        [1, 2, 3, 4],
        (value) async {
          if (value == 2) throw StateError('native projection failed');
          return 'point:$value';
        },
        batchSize: 2,
      );

      expect(results, ['point:1', null, 'point:3', 'point:4']);
    });

    test('returns an immutable empty result and validates batch size', () async {
      final empty = await WorldMapProjectionBatch.project<int, int>(
        const [],
        (value) async => value,
      );
      expect(empty, isEmpty);
      expect(
        WorldMapProjectionBatch.project<int, int>(
          [1],
          (value) async => value,
          batchSize: 0,
        ),
        throwsArgumentError,
      );
    });
  });
}
