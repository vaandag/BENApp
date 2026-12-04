import 'package:benapp/features/economy/data/pending_live_gift_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  test('pending live gift survives store recreation and is account/room scoped', () async {
    final firstStore = PendingLiveGiftStore();
    await firstStore.save(
      userId: 12,
      liveId: 34,
      giftKey: 'rose',
      requestId: 'live-gift-34-request-0001',
    );

    final nextStore = PendingLiveGiftStore();
    final restored = await nextStore.read(userId: 12, liveId: 34);
    expect(restored?.giftKey, 'rose');
    expect(restored?.requestId, 'live-gift-34-request-0001');
    expect(await nextStore.read(userId: 12, liveId: 35), isNull);
    expect(await nextStore.read(userId: 13, liveId: 34), isNull);
  });

  test('clearing one pending request does not clear another account room', () async {
    final store = PendingLiveGiftStore();
    await store.save(
      userId: 12,
      liveId: 34,
      giftKey: 'star',
      requestId: 'live-gift-34-request-0002',
    );
    await store.save(
      userId: 12,
      liveId: 35,
      giftKey: 'diamond',
      requestId: 'live-gift-35-request-0003',
    );

    await store.clear(userId: 12, liveId: 34);
    expect(await store.read(userId: 12, liveId: 34), isNull);
    expect(
      (await store.read(userId: 12, liveId: 35))?.giftKey,
      'diamond',
    );
  });

  test('invalid pending payload is discarded instead of being retried', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      'ben_pending_live_gift_12_34',
      '{"gift_key":"unknown","request_id":"bad"}',
    );

    final restored = await PendingLiveGiftStore().read(
      userId: 12,
      liveId: 34,
    );
    expect(restored, isNull);
    expect(preferences.getString('ben_pending_live_gift_12_34'), isNull);
  });

  test('corrupt persisted JSON is discarded safely', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      'ben_pending_live_gift_12_34',
      '{not-json',
    );

    final restored = await PendingLiveGiftStore().read(
      userId: 12,
      liveId: 34,
    );
    expect(restored, isNull);
    expect(preferences.getString('ben_pending_live_gift_12_34'), isNull);
  });

  test('invalid gift keys, request IDs and account IDs are rejected', () async {
    final store = PendingLiveGiftStore();
    await expectLater(
      store.save(
        userId: 12,
        liveId: 34,
        giftKey: 'gold',
        requestId: 'live-gift-34-request-0004',
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.save(
        userId: 12,
        liveId: 34,
        giftKey: 'rose',
        requestId: 'short',
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.read(userId: 0, liveId: 34),
      throwsArgumentError,
    );
  });
}
