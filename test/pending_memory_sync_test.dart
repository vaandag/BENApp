import 'package:benapp/services/pending_memory_sync.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('pending memory IDs are isolated between BEN accounts', () async {
    final queue = PendingMemorySync();

    await queue.add('memory-a', userId: 10);
    await queue.add('memory-b', userId: 20);

    expect(await queue.ids(userId: 10), {'memory-a'});
    expect(await queue.ids(userId: 20), {'memory-b'});

    await queue.remove('memory-a', userId: 10);
    expect(await queue.ids(userId: 10), isEmpty);
    expect(await queue.ids(userId: 20), {'memory-b'});
  });

  test('legacy IDs migrate only after the local owner is verified', () async {
    SharedPreferences.setMockInitialValues({
      'ben_pending_memory_sync_ids': ['old-a', 'old-b', 'old-unknown'],
    });
    final queue = PendingMemorySync();

    await queue.migrateLegacy(
      userId: 10,
      isOwnedByUser: (id) async => id == 'old-a',
    );

    expect(await queue.ids(userId: 10), {'old-a'});
    expect(await queue.legacyIds(), {'old-b', 'old-unknown'});

    await queue.migrateLegacy(
      userId: 20,
      isOwnedByUser: (id) async => id == 'old-b',
    );

    expect(await queue.ids(userId: 10), {'old-a'});
    expect(await queue.ids(userId: 20), {'old-b'});
    expect(await queue.legacyIds(), {'old-unknown'});
  });

  test('legacy unscoped IDs are not visible to an account before migration', () async {
    SharedPreferences.setMockInitialValues({
      'ben_pending_memory_sync_ids': ['old-a'],
    });
    final queue = PendingMemorySync();

    expect(await queue.ids(userId: 10), isEmpty);
    expect(await queue.legacyIds(), {'old-a'});
  });

  test('invalid account IDs and empty memory IDs are rejected', () async {
    final queue = PendingMemorySync();
    await expectLater(queue.ids(userId: 0), throwsArgumentError);
    await expectLater(queue.add('memory-a', userId: -1), throwsArgumentError);
    await expectLater(queue.add('   ', userId: 10), throwsArgumentError);
    await expectLater(
      queue.migrateLegacy(userId: 0, isOwnedByUser: (_) async => true),
      throwsArgumentError,
    );
  });
}
