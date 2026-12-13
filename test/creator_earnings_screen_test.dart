import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/features/economy/domain/economy_repository_contract.dart';
import 'package:benapp/screens/creator_earnings_screen.dart';

class _FakeEconomyRepository implements EconomyRepositoryContract {
  Map<String, dynamic> earnings = <String, dynamic>{
    'gift_count': 3,
    'total_gift_coins': 135,
    'pending_gift_coins': 100,
    'settled_gift_coins': 25,
    'legacy_gift_coins': 10,
    'withdrawable_amount': 0,
    'cash_payout_enabled': false,
    'unit': 'gift_coin',
    'items': <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 1,
        'gift_key': 'rose',
        'quantity': 2,
        'gross_coin_amount': 20,
        'status': 'pending',
        'sender_username': 'viewer_one',
        'created_at': '2026-12-13T12:30:00Z',
      },
    ],
  };
  bool fail = false;

  @override
  Future<Map<String, dynamic>> getCreatorEarnings({int limit = 30}) async {
    if (fail) throw Exception('network unavailable');
    return earnings;
  }

  @override
  Future<List<Map<String, dynamic>>> getLiveGiftCatalog() async => [];

  @override
  Future<Map<String, dynamic>> getCoinPackages() async => <String, dynamic>{};

  @override
  Future<Map<String, dynamic>> getCoinWallet() async => <String, dynamic>{};

  @override
  Future<void> sendCoinGift({
    required int recipientUserId,
    required int amount,
    String? idempotencyKey,
  }) async {}

  @override
  Future<Map<String, dynamic>> sendLiveGift({
    required int liveId,
    required String giftKey,
    int quantity = 1,
    String? idempotencyKey,
  }) async => <String, dynamic>{};

  @override
  Future<Map<String, dynamic>> verifyCoinPurchase({
    required String store,
    required String productId,
    required String verificationData,
    String? transactionId,
  }) async => <String, dynamic>{};
}

void main() {
  testWidgets('shows creator reward totals and recent gift records', (
    tester,
  ) async {
    final repository = _FakeEconomyRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: CreatorEarningsScreen(economyRepository: repository),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('TOPLAM HEDİYE JETONU'), findsOneWidget);
    expect(find.text('135'), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.text('25'), findsOneWidget);
    expect(find.text('Eski dönem hediye jetonları'), findsOneWidget);
    expect(find.text('Gül × 2'), findsOneWidget);
    expect(find.textContaining('viewer_one'), findsOneWidget);
    expect(find.text('+20'), findsOneWidget);
    expect(find.textContaining('Nakit para değildir'), findsOneWidget);
  });

  testWidgets('shows an empty state when no gift records exist', (
    tester,
  ) async {
    final repository = _FakeEconomyRepository()
      ..earnings = <String, dynamic>{
        'gift_count': 0,
        'total_gift_coins': 0,
        'pending_gift_coins': 0,
        'settled_gift_coins': 0,
        'legacy_gift_coins': 0,
        'items': <Map<String, dynamic>>[],
      };
    await tester.pumpWidget(
      MaterialApp(
        home: CreatorEarningsScreen(economyRepository: repository),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();

    expect(find.text('Henüz hediye kaydın yok'), findsOneWidget);
  });

  testWidgets('shows a recoverable error when the API fails', (
    tester,
  ) async {
    final repository = _FakeEconomyRepository()..fail = true;
    await tester.pumpWidget(
      MaterialApp(
        home: CreatorEarningsScreen(economyRepository: repository),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Yayıncı kazançları alınamadı'), findsOneWidget);
    expect(find.byTooltip('Tekrar dene'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.text('Henüz hediye kaydın yok'), findsOneWidget);
  });
}
