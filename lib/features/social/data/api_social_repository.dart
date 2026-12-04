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
      query: viewerId == null ? null : {'viewer_id': '$viewerId'},
    );
    if (result is! Map) {
      throw const FormatException('Kullanıcı profili geçersiz biçimde döndü.');
    }
    return Map<String, dynamic>.from(result);
  }

  @override
  Future<Map<String, dynamic>> updateOwnProfile({
    required String username,
    required String bio,
    required String avatarUrl,
    required String bioFont,
    required int bioColor,
  }) async {
    final normalizedUsername = username.trim();
    if (normalizedUsername.length < 3 || normalizedUsername.length > 30) {
      throw ArgumentError('Kullanıcı adı 3-30 karakter olmalı.');
    }
    if (bio.length > 500 || bioFont.length > 40) {
      throw ArgumentError('Profil bilgileri geçersiz.');
    }
    final result = await _api.post('users/profile', body: {
      'username': normalizedUsername,
      'bio': bio,
      'avatar_url': avatarUrl,
      'bio_font': bioFont,
      'bio_color': bioColor,
    });
    if (result is! Map || result['user'] is! Map) {
      throw const FormatException('Profil güncellemesi doğrulanamadı.');
    }
    return Map<String, dynamic>.from(result['user'] as Map);
  }

  @override
  Future<Map<String, dynamic>> getProgression() async {
    final result = await _api.get('rank');
    if (result is! Map) {
      throw const FormatException('İlerleme bilgisi geçersiz biçimde döndü.');
    }
    return Map<String, dynamic>.from(result);
  }

  @override
  Future<List<Map<String, dynamic>>> listMemoryComments(int memoryId) async {
    if (memoryId <= 0) throw ArgumentError('Geçerli anı kimliği gerekli.');
    final result = await _api.get('memories/$memoryId/comments');
    final rows = result is List
        ? result
        : result is Map && result['data'] is List
            ? result['data'] as List
            : const <dynamic>[];
    return rows.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<int> createComment({
    required int memoryId,
    required String body,
    int? parentCommentId,
  }) async {
    final normalizedBody = body.trim();
    if (memoryId <= 0 || normalizedBody.isEmpty || normalizedBody.length > 5000) {
      throw ArgumentError('Geçerli anı ve 1-5000 karakterlik yorum gerekli.');
    }
    final result = await _api.post('comments', body: {
      'memory_id': memoryId,
      'body': normalizedBody,
      if (parentCommentId != null && parentCommentId > 0)
        'parent_comment_id': parentCommentId,
    });
    final id = result is Map ? int.tryParse('${result['id'] ?? ''}') : null;
    if (id == null || id <= 0) {
      throw const FormatException('Sunucu yorumu kaydettiğini doğrulamadı.');
    }
    return id;
  }

  @override
  Future<void> editComment({required int commentId, required String body}) async {
    final normalizedBody = body.trim();
    if (commentId <= 0 || normalizedBody.isEmpty || normalizedBody.length > 5000) {
      throw ArgumentError('Geçerli yorum ve 1-5000 karakterlik metin gerekli.');
    }
    await _api.post('comments/$commentId/edit', body: {'body': normalizedBody});
  }

  @override
  Future<Map<String, dynamic>> toggleCommentLike(int commentId) async {
    if (commentId <= 0) throw ArgumentError('Geçerli yorum kimliği gerekli.');
    final result = await _api.post('comments/$commentId/like');
    if (result is! Map || result['active'] is! bool) {
      throw const FormatException('Yorum beğeni durumu doğrulanamadı.');
    }
    return Map<String, dynamic>.from(result);
  }

  @override
  Future<void> deleteComment(int commentId) async {
    if (commentId <= 0) throw ArgumentError('Geçerli yorum kimliği gerekli.');
    await _api.delete('comments/$commentId');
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
