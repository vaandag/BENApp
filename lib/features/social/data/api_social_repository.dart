import '../../../core/network/api_client.dart';
import '../domain/social_repository_contract.dart';

/// BEN API adapter for Social. Existing routes and request payloads stay intact.
final class ApiSocialRepository implements SocialRepositoryContract {
  const ApiSocialRepository(this._api);

  final ApiClient _api;

  @override
  Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    final result = await _api.get('users', query: {'q': query});
    if (result is! List) return const <Map<String, dynamic>>[];
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<Map<String, dynamic>> getUser(
    int userId, {
    int? viewerId,
  }) async {
    final result = await _api.get(
      'users/$userId',
      query: if (viewerId == null) null else {'viewer_id': '$viewerId'},
    );
    if (result is! Map) {
      throw const FormatException('Kullanıcı profili geçersiz biçimde döndü.');
    }
    return Map<String, dynamic>.from(result);
  }

  @override
  Future<Map<String, dynamic>> followUser({
    required int followerId,
    required int followingId,
  }) async {
    final result = await _api.post(
      'follow',
      body: {
        'follower_id': followerId,
        'following_id': followingId,
      },
    );
    if (result is! Map) {
      throw const FormatException('Takip işlemi geçersiz biçimde döndü.');
    }
    return Map<String, dynamic>.from(result);
  }
}
