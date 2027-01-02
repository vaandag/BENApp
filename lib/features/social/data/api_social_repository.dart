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
  Future<List<Map<String, dynamic>>> listFollowers(int userId) =>
      _listRelationshipUsers('users/followers', userId);

  @override
  Future<List<Map<String, dynamic>>> listFollowing(int userId) =>
      _listRelationshipUsers('users/following', userId);

  Future<List<Map<String, dynamic>>> _listRelationshipUsers(
    String endpoint,
    int userId,
  ) async {
    if (userId <= 0) throw ArgumentError('Geçerli kullanıcı kimliği gerekli.');
    final result = await _api.get(endpoint, query: {'user_id': '$userId'});
    if (result is! List) {
      throw const FormatException('Takip listesi geçersiz biçimde döndü.');
    }
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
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
  Future<List<Map<String, dynamic>>> listClans({
    String query = '',
    String scope = 'all',
  }) async {
    final result = await _api.get('clans', query: {
      'q': query.trim(),
      'scope': scope,
    });
    if (result is! List) return const <Map<String, dynamic>>[];
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<Map<String, dynamic>> createClan({
    required String name,
    required String description,
    required String category,
    required String joinPolicy,
  }) async {
    final normalizedName = name.trim();
    final normalizedDescription = description.trim();
    if (normalizedName.runes.length < 3 || normalizedName.runes.length > 40) {
      throw ArgumentError('Klan adı 3-40 karakter arasında olmalı.');
    }
    if (normalizedDescription.runes.length > 300) {
      throw ArgumentError('Klan açıklaması en fazla 300 karakter olmalı.');
    }
    if (!const ['open', 'approval'].contains(joinPolicy)) {
      throw ArgumentError('Klan katılım ayarı geçersiz.');
    }
    final result = await _api.post('clans', body: {
      'name': normalizedName,
      'description': normalizedDescription,
      'category': category.trim(),
      'join_policy': joinPolicy,
    });
    if (result is! Map || result['clan'] is! Map) {
      throw const FormatException('Klan oluşturma sonucu doğrulanamadı.');
    }
    return Map<String, dynamic>.from(result['clan'] as Map);
  }

  @override
  Future<Map<String, dynamic>> getClan(int clanId) async {
    if (clanId <= 0) throw ArgumentError('Geçerli klan kimliği gerekli.');
    final result = await _api.get('clans/$clanId');
    if (result is! Map || result['clan'] is! Map) {
      throw const FormatException('Klan bilgisi geçersiz biçimde döndü.');
    }
    return Map<String, dynamic>.from(result['clan'] as Map);
  }

  @override
  Future<Map<String, dynamic>> joinClan(int clanId) async {
    if (clanId <= 0) throw ArgumentError('Geçerli klan kimliği gerekli.');
    final result = await _api.post('clans/$clanId/join');
    if (result is! Map || result['status'] is! String) {
      throw const FormatException('Klan katılım sonucu doğrulanamadı.');
    }
    return Map<String, dynamic>.from(result);
  }

  @override
  Future<void> leaveClan(int clanId) async {
    if (clanId <= 0) throw ArgumentError('Geçerli klan kimliği gerekli.');
    await _api.post('clans/$clanId/leave');
  }

  @override
  Future<void> closeClan(int clanId) async {
    if (clanId <= 0) throw ArgumentError('Geçerli klan kimliği gerekli.');
    await _api.post('clans/$clanId/close');
  }

  @override
  Future<List<Map<String, dynamic>>> listClanMessages(int clanId) async {
    if (clanId <= 0) throw ArgumentError('Geçerli klan kimliği gerekli.');
    final result = await _api.get('clans/$clanId/messages');
    if (result is! List) return const <Map<String, dynamic>>[];
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<int> sendClanMessage({
    required int clanId,
    required String body,
  }) async {
    final normalizedBody = body.trim();
    if (clanId <= 0 || normalizedBody.isEmpty ||
        normalizedBody.runes.length > 1000) {
      throw ArgumentError('Klan mesajı 1-1000 karakter arasında olmalı.');
    }
    final result = await _api.post(
      'clans/$clanId/messages',
      body: {'body': normalizedBody},
    );
    final id = result is Map ? int.tryParse('${result['id'] ?? ''}') : null;
    if (id == null || id <= 0) {
      throw const FormatException('Klan mesajı kaydedilemedi.');
    }
    return id;
  }

  @override
  Future<List<Map<String, dynamic>>> listClanRequests(int clanId) async {
    if (clanId <= 0) throw ArgumentError('Geçerli klan kimliği gerekli.');
    final result = await _api.get('clans/$clanId/requests');
    if (result is! List) return const <Map<String, dynamic>>[];
    return result
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<void> reviewClanRequest({
    required int clanId,
    required int userId,
    required String decision,
  }) async {
    if (clanId <= 0 || userId <= 0 ||
        !const ['approve', 'reject'].contains(decision)) {
      throw ArgumentError('Katılım isteği geçersiz.');
    }
    await _api.post(
      'clans/$clanId/requests/$userId',
      body: {'decision': decision},
    );
  }

  @override
  Future<void> removeClanMember({
    required int clanId,
    required int userId,
  }) async {
    if (clanId <= 0 || userId <= 0) {
      throw ArgumentError('Geçerli klan ve üye kimliği gerekli.');
    }
    await _api.post('clans/$clanId/members/$userId/remove');
  }

  @override
  Future<void> setClanMemberRole({
    required int clanId,
    required int userId,
    required String role,
  }) async {
    if (clanId <= 0 || userId <= 0 ||
        !const ['admin', 'member'].contains(role)) {
      throw ArgumentError('Klan üye rolü geçersiz.');
    }
    await _api.post(
      'clans/$clanId/members/$userId/role',
      body: {'role': role},
    );
  }


  @override
  Future<Map<String, dynamic>> getClanActivities(int clanId) async {
    if (clanId <= 0) throw ArgumentError('Geçerli klan kimliği gerekli.');
    final result = await _api.get('clans/$clanId/activities');
    if (result is! Map || result['events'] is! List || result['missions'] is! List) {
      throw const FormatException('Klan etkinlikleri ve görevleri geçersiz biçimde döndü.');
    }
    return Map<String, dynamic>.from(result);
  }


  @override
  Future<List<Map<String, dynamic>>> listClanMapEvents({
    required double south,
    required double west,
    required double north,
    required double east,
  }) async {
    final coordinates = [south, west, north, east];
    if (coordinates.any((value) => !value.isFinite) ||
        south < -90 || north > 90 || south >= north ||
        west < -180 || west > 180 || east < -180 || east > 180) {
      throw ArgumentError('Harita etkinlik alanı geçersiz.');
    }
    final result = await _api.get('map/clan-events', query: {
      'south': '$south',
      'west': '$west',
      'north': '$north',
      'east': '$east',
    });
    if (result is! Map || result['events'] is! List) {
      throw const FormatException('Harita etkinlikleri geçersiz biçimde döndü.');
    }
    return (result['events'] as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<int> createClanEvent({
    required int clanId,
    required String title,
    required String description,
    required String locationName,
    required double latitude,
    required double longitude,
    required DateTime startsAt,
    required DateTime endsAt,
    int? capacity,
  }) async {
    final cleanTitle = title.trim();
    final cleanLocation = locationName.trim();
    if (clanId <= 0 ||
        cleanTitle.runes.length < 3 || cleanTitle.runes.length > 70 ||
        description.runes.length > 500 ||
        cleanLocation.runes.length < 2 || cleanLocation.runes.length > 140 ||
        !latitude.isFinite || !longitude.isFinite ||
        latitude < -90 || latitude > 90 || longitude < -180 || longitude > 180 ||
        !endsAt.isAfter(startsAt) ||
        (capacity != null && (capacity < 2 || capacity > 500))) {
      throw ArgumentError('Etkinlik bilgileri geçersiz.');
    }
    final result = await _api.post('clans/$clanId/events', body: {
      'title': cleanTitle,
      'description': description.trim(),
      'location_name': cleanLocation,
      'latitude': latitude,
      'longitude': longitude,
      'starts_at': startsAt.toUtc().toIso8601String(),
      'ends_at': endsAt.toUtc().toIso8601String(),
      'capacity': capacity,
    });
    final id = result is Map ? int.tryParse('${result['id'] ?? ''}') : null;
    if (id == null || id <= 0) {
      throw const FormatException('Klan etkinliği kaydedilemedi.');
    }
    return id;
  }

  @override
  Future<void> updateClanEventRsvp({
    required int clanId,
    required int eventId,
    required String status,
  }) async {
    if (clanId <= 0 || eventId <= 0 ||
        !const ['going', 'interested', 'cancel'].contains(status)) {
      throw ArgumentError('Etkinlik katılım durumu geçersiz.');
    }
    await _api.post(
      'clans/$clanId/events/$eventId/rsvp',
      body: {'status': status},
    );
  }

  @override
  Future<void> cancelClanEvent({required int clanId, required int eventId}) async {
    if (clanId <= 0 || eventId <= 0) {
      throw ArgumentError('Geçerli etkinlik kimliği gerekli.');
    }
    await _api.post('clans/$clanId/events/$eventId/cancel');
  }

  @override
  Future<void> markClanEventAttended({
    required int clanId,
    required int eventId,
    required int userId,
  }) async {
    if (clanId <= 0 || eventId <= 0 || userId <= 0) {
      throw ArgumentError('Geçerli etkinlik ve üye kimliği gerekli.');
    }
    await _api.post(
      'clans/$clanId/events/$eventId/attendance',
      body: {'user_id': userId},
    );
  }

  @override
  Future<int> createClanMission({
    required int clanId,
    required String title,
    required String description,
    required int targetCount,
    required DateTime endsAt,
    String? locationName,
    double? latitude,
    double? longitude,
  }) async {
    final cleanTitle = title.trim();
    final cleanLocation = locationName?.trim();
    final hasLatitude = latitude != null;
    final hasLongitude = longitude != null;
    if (clanId <= 0 ||
        cleanTitle.runes.length < 3 || cleanTitle.runes.length > 70 ||
        description.runes.length > 500 ||
        targetCount < 2 || targetCount > 500 ||
        hasLatitude != hasLongitude ||
        (!hasLatitude && cleanLocation != null && cleanLocation.isNotEmpty)) {
      throw ArgumentError('Ortak görev bilgileri geçersiz.');
    }
    if (latitude != null && longitude != null &&
        (!latitude.isFinite || !longitude.isFinite ||
            latitude < -90 || latitude > 90 ||
            longitude < -180 || longitude > 180 ||
            (cleanLocation?.runes.length ?? 0) < 2 ||
            (cleanLocation?.runes.length ?? 0) > 140)) {
      throw ArgumentError('Ortak görev konumu geçersiz.');
    }
    final result = await _api.post('clans/$clanId/missions', body: {
      'title': cleanTitle,
      'description': description.trim(),
      'target_count': targetCount,
      'ends_at': endsAt.toUtc().toIso8601String(),
      'location_name': cleanLocation,
      'latitude': latitude,
      'longitude': longitude,
    });
    final id = result is Map ? int.tryParse('${result['id'] ?? ''}') : null;
    if (id == null || id <= 0) {
      throw const FormatException('Ortak görev kaydedilemedi.');
    }
    return id;
  }

  @override
  Future<Map<String, dynamic>> contributeToClanMission({
    required int clanId,
    required int missionId,
    double? latitude,
    double? longitude,
    double? accuracy,
  }) async {
    if (clanId <= 0 || missionId <= 0 ||
        (latitude == null) != (longitude == null) ||
        (accuracy != null && (!accuracy.isFinite || accuracy < 0))) {
      throw ArgumentError('Görev katkısı konumu geçersiz.');
    }
    if (latitude != null && longitude != null &&
        (!latitude.isFinite || !longitude.isFinite ||
            latitude < -90 || latitude > 90 ||
            longitude < -180 || longitude > 180)) {
      throw ArgumentError('Görev katkısı konumu geçersiz.');
    }
    final result = await _api.post(
      'clans/$clanId/missions/$missionId/contribute',
      body: {
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
        if (accuracy != null) 'accuracy': accuracy,
      },
    );
    if (result is! Map || result['progress_count'] == null) {
      throw const FormatException('Görev katkısı doğrulanamadı.');
    }
    return Map<String, dynamic>.from(result);
  }

  @override
  Future<void> cancelClanMission({required int clanId, required int missionId}) async {
    if (clanId <= 0 || missionId <= 0) {
      throw ArgumentError('Geçerli ortak görev kimliği gerekli.');
    }
    await _api.post('clans/$clanId/missions/$missionId/cancel');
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
