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
  Future<Map<String, dynamic>> sendLiveGift({
    required int liveId,
    required String giftKey,
    String? idempotencyKey,
  }) async {
    final normalizedKey = giftKey.trim();
    if (liveId <= 0 || normalizedKey.isEmpty) {
      throw ArgumentError('A valid live session and gift key are required.');
    }
    final requestKey = _validatedIdempotencyKey(idempotencyKey);

    final result = await _api.post(
      'live/$liveId/gift',
      body: {
        'gift_key': normalizedKey,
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
