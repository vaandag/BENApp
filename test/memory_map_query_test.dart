import 'package:benapp/features/memories/domain/memory_map_query.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MemoryMapBounds', () {
    test('serializes a regular viewport with stable coordinate precision', () {
      final bounds = MemoryMapBounds(
        south: 40.98765432,
        west: 28.91234567,
        north: 41.12345678,
        east: 29.12345678,
      );

      expect(bounds.crossesAntimeridian, isFalse);
      expect(bounds.toQueryParameters(), {
        'south': '40.987654',
        'west': '28.912346',
        'north': '41.123457',
        'east': '29.123457',
      });
    });

    test('preserves antimeridian crossing bounds', () {
      final bounds = MemoryMapBounds(
        south: -10,
        west: 170,
        north: 10,
        east: -170,
      );

      expect(bounds.crossesAntimeridian, isTrue);
      expect(bounds.toQueryParameters()['west'], '170.000000');
      expect(bounds.toQueryParameters()['east'], '-170.000000');
    });

    test('rejects invalid or non-finite rectangles', () {
      expect(
        () => MemoryMapBounds(
          south: 42,
          west: 28,
          north: 41,
          east: 30,
        ),
        throwsArgumentError,
      );
      expect(
        () => MemoryMapBounds(
          south: -91,
          west: 28,
          north: 41,
          east: 30,
        ),
        throwsArgumentError,
      );
      expect(
        () => MemoryMapBounds(
          south: 40,
          west: double.nan,
          north: 41,
          east: 30,
        ),
        throwsArgumentError,
      );
    });
  });
}
