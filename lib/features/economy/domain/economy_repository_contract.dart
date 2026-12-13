/// BEN Economy operations used by wallet, gifting and live experiences.
///
/// Sender identity is deliberately omitted from write operations: the backend
/// resolves it from the authenticated session.
abstract interface class EconomyRepositoryContract {
  Future<void> sendCoinGift({
    required int recipientUserId,
    required int amount,
    String? idempotencyKey,
  });

  Future<List<Map<String, dynamic>>> getLiveGiftCatalog();

  Future<Map<String, dynamic>> getCreatorEarnings({int limit = 30});

  Future<List<Map<String, dynamic>>> getCoinPackages();

  Future<Map<String, dynamic>> getCoinWallet();

  Future<Map<String, dynamic>> verifyCoinPurchase({
    required String store,
    required String productId,
    required String verificationData,
    String? transactionId,
  });

  Future<Map<String, dynamic>> sendLiveGift({
    required int liveId,
    required String giftKey,
    int quantity = 1,
    String? idempotencyKey,
  });
}
