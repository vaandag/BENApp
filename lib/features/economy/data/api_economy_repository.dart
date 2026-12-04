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
  }) async {
    if (recipientUserId <= 0 || amount <= 0) {
      throw ArgumentError('A valid recipient and positive coin amount are required.');
    }

    await _api.post(
      'coins/gift',
      body: {
        'to_user': recipientUserId,
        'amount': amount,
      },
    );
  }

  @override
  Future<Map<String, dynamic>> sendLiveGift({
    required int liveId,
    required String giftKey,
  }) async {
    final normalizedKey = giftKey.trim();
    if (liveId <= 0 || normalizedKey.isEmpty) {
      throw ArgumentError('A valid live session and gift key are required.');
    }

    final result = await _api.post(
      'live/$liveId/gift',
      body: {'gift_key': normalizedKey},
    );
    if (result is! Map) {
      throw const FormatException('Canlı hediye yanıtı geçersiz.');
    }
    return Map<String, dynamic>.from(result);
  }
}
