import 'package:benapp/core/paging/cursor_page.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fromItems uses last returned ID and detects a full page', () {
    final page = CursorPage<Map<String, dynamic>>.fromItems(
      items: [
        {'id': 90},
        {'id': 80},
        {'id': 70},
      ],
      currentCursor: 100,
      limit: 3,
      cursorOf: (item) => item['id'] as int,
    );

    expect(page.items.map((item) => item['id']), [90, 80, 70]);
    expect(page.nextCursor, 70);
    expect(page.hasMore, isTrue);
    expect(() => page.items.add({'id': 60}), throwsUnsupportedError);
  });

  test('fromItems preserves the cursor for an empty terminal page', () {
    final page = CursorPage<int>.fromItems(
      items: const [],
      currentCursor: 40,
      limit: 20,
      cursorOf: (value) => value,
    );

    expect(page.items, isEmpty);
    expect(page.nextCursor, 40);
    expect(page.hasMore, isFalse);
  });

  test('fromItems rejects invalid cursor parameters', () {
    expect(
      () => CursorPage<int>.fromItems(
        items: const [],
        currentCursor: -1,
        limit: 10,
        cursorOf: (value) => value,
      ),
      throwsArgumentError,
    );
    expect(
      () => CursorPage<int>.fromItems(
        items: const [],
        currentCursor: 0,
        limit: 101,
        cursorOf: (value) => value,
      ),
      throwsArgumentError,
    );
  });
}
