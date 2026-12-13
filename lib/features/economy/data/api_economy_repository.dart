import '../../../core/network/api_client.dart';
import '../domain/economy_repository_contract.dart';

/// BEN API adapter for coin transfers and live-room gifts.
///
/// Endpoint paths and payload keys are kept compatible with the existing PHP
/// Economy module. Authorization and balance checks remain server-owned.
final class ApiEconomyRepository implements EconomyRepositoryContract {
  const ApiEconomyRepository(this._api);

  final ApiClient _api;

  @override
  Future<void> sendCoinGift({
    required int recipientUserId,
    required int amount,
    String? idempotencyKey,
  }) async {
    if (recipientUserId <= 0 || amount <= 0) {
      throw ArgumentError('A valid recipient and positive coin amount are required.');
    }
    final requestKey = _validatedIdempotencyKey(idempotencyKey);

    await _api.post(
      'coins/gift',
      body: {
        'to_user': recipientUserId,
        'amount': amount,
        if (requestKey != null) 'idempotency_key': requestKey,
      },
    );
  }

  @override
  Future<List<Map<String, dynamic>>> getLiveGiftCatalog() async {
    final result = await _api.get('live/gifts/catalog');
    if (result is! Map || result['gifts'] is! List) {
      throw const FormatException('Canlı hediye kataloğu yanıtı geçersiz.');
    }
    return (result['gifts'] as List)
        .whereType<Map>()
        .map((gift) => Map<String, dynamic>.from(gift))
        .toList(growable: false);
  }

  @override
  Future<Map<String, dynamic>> getCoinPackages() async {
    final result = await _api.get('coins/products');
    if (result is! Map || result['packages'] is! List) {
      throw const FormatException('Jeton paketleri yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(result)
      ..['packages'] = (result['packages'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false);
  }

  @override
  Future<Map<String, dynamic>> getCoinWallet() async {
    final result = await _api.get('coins/wallet');
    if (result is! Map) {
      throw const FormatException('Jeton cüzdanı yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(result);
  }

  @override
  Future<Map<String, dynamic>> verifyCoinPurchase({
    required String store,
    required String productId,
    required String verificationData,
    String? transactionId,
  }) async {
    final normalizedStore = store.trim().toLowerCase();
    final normalizedProductId = productId.trim();
    if (!const {'apple', 'google'}.contains(normalizedStore) ||
        normalizedProductId.isEmpty ||
        verificationData.trim().isEmpty) {
      throw ArgumentError('Geçerli mağaza ve satın alma doğrulama bilgisi gerekli.');
    }
    final result = await _api.post(
      'coins/purchases/verify',
      body: {
        'store': normalizedStore,
        'product_id': normalizedProductId,
        'verification_data': verificationData,
        if (transactionId != null && transactionId.trim().isNotEmpty)
          'transaction_id': transactionId.trim(),
      },
    );
    if (result is! Map) {
      throw const FormatException('Satın alma doğrulama yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(result);
  }

  @override
  Future<Map<String, dynamic>> getCreatorEarnings({int limit = 30}) async {
    if (limit < 1 || limit > 100) {
      throw ArgumentError('Creator earnings page size must be between 1 and 100.');
    }
    final result = await _api.get(
      'creator/earnings',
      query: {'limit': '$limit'},
    );
    if (result is! Map) {
      throw const FormatException('Yayıncı kazanç yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(result);
  }

  @override
  Future<Map<String, dynamic>> sendLiveGift({
    required int liveId,
    required String giftKey,
    int quantity = 1,
    String? idempotencyKey,
  }) async {
    final normalizedKey = giftKey.trim();
    if (liveId <= 0 || normalizedKey.isEmpty || quantity < 1 || quantity > 99) {
      throw ArgumentError('A valid live session and gift key are required.');
    }
    final requestKey = _validatedIdempotencyKey(idempotencyKey);

    final result = await _api.post(
      'live/$liveId/gift',
      body: {
        'gift_key': normalizedKey,
        'quantity': quantity,
        if (requestKey != null) 'idempotency_key': requestKey,
      },
    );
    if (result is! Map) {
      throw const FormatException('Canlı hediye yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(result);
  }

  String? _validatedIdempotencyKey(String? value) {
    if (value == null) return null;
    final key = value.trim();
    final validLength = key.length >= 12 && key.length <= 128;
    final validCharacters = key.codeUnits.every((unit) =>
        (unit >= 48 && unit <= 57) ||
        (unit >= 65 && unit <= 90) ||
        (unit >= 97 && unit <= 122) ||
        unit == 46 ||
        unit == 95 ||
        unit == 58 ||
        unit == 45);
    if (!validLength || !validCharacters) {
      throw ArgumentError('İşlem anahtarı 12-128 güvenli karakterden oluşmalı.');
    }
    return key;
  }
}
