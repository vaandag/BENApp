import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/economy/data/api_economy_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('coin gift preserves the existing route and request payload', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/coins/gift');
      expect(
        jsonDecode(request.body),
        {'to_user': 42, 'amount': 25},
      );
      return http.Response(
        '{"ok":true}',
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      await ApiEconomyRepository(api).sendCoinGift(
        recipientUserId: 42,
        amount: 25,
      );
    } finally {
      await api.close();
    }
  });

  test('live gift catalog is read from the server', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/live/gifts/catalog');
      return http.Response(
        jsonEncode({
          'ok': true,
          'gifts': [
            {
              'key': 'rose',
              'name': 'Gül',
              'emoji': '🌹',
              'coin_price': 10,
              'category': 'popular',
              'effect': 'small',
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final gifts = await ApiEconomyRepository(api).getLiveGiftCatalog();
      expect(gifts, hasLength(1));
      expect(gifts.single['key'], 'rose');
      expect(gifts.single['coin_price'], 10);
    } finally {
      await api.close();
    }
  });

  test('creator earnings are read as non-withdrawable gift coins', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/creator/earnings');
      expect(request.url.queryParameters, {'limit': '20'});
      return http.Response(
        jsonEncode({
          'gift_count': 2,
          'total_gift_coins': 75,
          'pending_gift_coins': 75,
          'settled_gift_coins': 0,
          'withdrawable_amount': 0,
          'cash_payout_enabled': false,
          'unit': 'gift_coin',
          'items': [],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final earnings =
          await ApiEconomyRepository(api).getCreatorEarnings(limit: 20);
      expect(earnings['pending_gift_coins'], 75);
      expect(earnings['withdrawable_amount'], 0);
      expect(earnings['cash_payout_enabled'], false);
    } finally {
      await api.close();
    }
  });

  test('coin packages are read with the store enabled state', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/coins/products');
      return http.Response(
        jsonEncode({
          'ok': true,
          'purchases_enabled': false,
          'packages': [
            {'product_id': 'ben_coins_100', 'coins': 100},
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final catalog = await ApiEconomyRepository(api).getCoinPackages();
      final packages = catalog['packages'] as List;
      expect(packages, hasLength(1));
      expect((packages.single as Map)['product_id'], 'ben_coins_100');
      expect((packages.single as Map)['coins'], 100);
      expect(catalog['purchases_enabled'], false);
    } finally {
      await api.close();
    }
  });

  test('coin wallet reads server balance and purchase history', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/coins/wallet');
      return http.Response(
        jsonEncode({
          'ok': true,
          'available_coins': 750,
          'transactions': [],
          'purchases': [],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final wallet = await ApiEconomyRepository(api).getCoinWallet();
      expect(wallet['available_coins'], 750);
      expect(wallet['purchases'], isEmpty);
    } finally {
      await api.close();
    }
  });

  test('store purchase verification sends provider proof to backend', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/coins/purchases/verify');
      expect(
        jsonDecode(request.body),
        {
          'store': 'apple',
          'product_id': 'ben_coins_100',
          'verification_data': 'signed-store-transaction',
          'transaction_id': '1000000123456789',
        },
      );
      return http.Response(
        jsonEncode({'ok': true, 'available_coins': 100}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final result = await ApiEconomyRepository(api).verifyCoinPurchase(
        store: ' Apple ',
        productId: ' ben_coins_100 ',
        verificationData: 'signed-store-transaction',
        transactionId: '1000000123456789',
      );
      expect(result['available_coins'], 100);
    } finally {
      await api.close();
    }
  });

  test('live gift maps the existing route and returns the sender balance', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/live/17/gift');
      expect(jsonDecode(request.body), {'gift_key': 'rose', 'quantity': 3, 'idempotency_key': 'live-gift-test-request-0001'});
      return http.Response(
        jsonEncode({
          'ok': true,
          'gift': 'Gül',
          'gift_key': 'rose',
          'quantity': 3,
          'unit_amount': 10,
          'amount': 30,
          'sender_balance': 90,
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final receipt = await ApiEconomyRepository(api).sendLiveGift(
        liveId: 17,
        giftKey: ' rose ',
        quantity: 3,
        idempotencyKey: 'live-gift-test-request-0001',
      );
      expect(receipt['gift_key'], 'rose');
      expect(receipt['quantity'], 3);
      expect(receipt['unit_amount'], 10);
      expect(receipt['amount'], 30);
      expect(receipt['sender_balance'], 90);
    } finally {
      await api.close();
    }
  });

  test('invalid gift input is rejected before making a request', () async {
    var requestCount = 0;
    final client = MockClient((request) async {
      requestCount++;
      return http.Response('{}', 200);
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiEconomyRepository(api);
      await expectLater(
        repository.sendCoinGift(recipientUserId: 0, amount: 10),
        throwsArgumentError,
      );
      await expectLater(
        repository.sendLiveGift(liveId: 0, giftKey: 'rose'),
        throwsArgumentError,
      );
      await expectLater(
        repository.sendLiveGift(
          liveId: 17,
          giftKey: 'rose',
          idempotencyKey: 'short',
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.sendLiveGift(
          liveId: 17,
          giftKey: 'rose',
          quantity: 100,
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.verifyCoinPurchase(
          store: 'unknown',
          productId: 'ben_coins_100',
          verificationData: 'proof',
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.verifyCoinPurchase(
          store: 'google',
          productId: '',
          verificationData: 'proof',
        ),
        throwsArgumentError,
      );
      expect(requestCount, 0);
    } finally {
      await api.close();
    }
  });

  test('coin gift forwards a validated idempotency key', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/coins/gift');
      expect(
        jsonDecode(request.body),
        {
          'to_user': 9,
          'amount': 5,
          'idempotency_key': 'coin-gift-request-00001',
        },
      );
      return http.Response(
        '{"ok":true}',
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      await ApiEconomyRepository(api).sendCoinGift(
        recipientUserId: 9,
        amount: 5,
        idempotencyKey: ' coin-gift-request-00001 ',
      );
    } finally {
      await api.close();
    }
  });

  test('unsafe or oversized idempotency keys are rejected before requests', () async {
    var requestCount = 0;
    final client = MockClient((request) async {
      requestCount++;
      return http.Response('{"ok":true}', 200);
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiEconomyRepository(api);
      await expectLater(
        repository.sendCoinGift(
          recipientUserId: 9,
          amount: 5,
          idempotencyKey: 'coin gift request 0001',
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.sendLiveGift(
          liveId: 17,
          giftKey: 'rose',
          idempotencyKey: 'x' * 129,
        ),
        throwsArgumentError,
      );
      expect(requestCount, 0);
    } finally {
      await api.close();
    }
  });

  test('live gift rejects a non-object response', () async {
    final client = MockClient((request) async => http.Response(
          '[]',
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ));
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      await expectLater(
        ApiEconomyRepository(api).sendLiveGift(
          liveId: 17,
          giftKey: 'rose',
        ),
        throwsFormatException,
      );
    } finally {
      await api.close();
    }
  });
}
