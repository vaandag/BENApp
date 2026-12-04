import '../../../core/network/api_client.dart';
import '../domain/connect_repository_contract.dart';
import '../domain/notification_feed.dart';

/// BEN API adapter. Endpoint names and serialized payloads remain backward
/// compatible; presentation code uses the named live-session operations.
final class ApiConnectRepository implements ConnectRepositoryContract {
  const ApiConnectRepository(this._api);

  final ApiClient _api;

  @override
  Future<dynamic> get(String endpoint, {Map<String, String>? query}) =>
      _api.get(endpoint, query: query);

  @override
  Future<dynamic> post(String endpoint, {Object? body}) =>
      _api.post(endpoint, body: body);

  @override
  Future<dynamic> delete(String endpoint) => _api.delete(endpoint);

  @override
  Future<List<Map<String, dynamic>>> listNotifications({int? userId}) async {
    final result = await _api.get(
      'notifications',
      query: userId == null ? null : {'user_id': '$userId'},
    );
    final rows = result is List ? result : const <dynamic>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<NotificationFeed> fetchNotificationFeed({
    int afterId = 0,
    int limit = 50,
  }) async {
    if (afterId < 0 || limit < 1 || limit > 100) {
      throw ArgumentError('Bildirim feed cursor veya limit değeri geçersiz.');
    }
    final result = await _api.get(
      'notifications/feed',
      query: {
        'after_id': '$afterId',
        'limit': '$limit',
      },
    );
    if (result is! Map) {
      throw const FormatException('Bildirim feed yanıtı geçersiz.');
    }
    return NotificationFeed.fromJson(result, limit: limit);
  }

  @override
  Future<int> unreadNotificationCount() async {
    final result = await _api.get('notifications/unread-count');
    if (result is! Map) {
      throw const FormatException('Okunmamış bildirim sayısı yanıtı geçersiz.');
    }
    final count = int.tryParse('${result['count'] ?? 0}');
    if (count == null || count < 0) {
      throw const FormatException('Okunmamış bildirim sayısı geçersiz.');
    }
    return count;
  }

  @override
  Future<void> markNotificationRead(int notificationId) async {
    if (notificationId <= 0) {
      throw ArgumentError('Geçerli bildirim kimliği gerekli.');
    }
    await _api.post('notifications/$notificationId/read');
  }

  @override
  Future<void> markAllNotificationsRead() async {
    await _api.post('notifications/read');
  }

  @override
  Future<void> deleteNotification(int notificationId) async {
    if (notificationId <= 0) {
      throw ArgumentError('Geçerli bildirim kimliği gerekli.');
    }
    await _api.delete('notifications/$notificationId');
  }

  @override
  Future<List<Map<String, dynamic>>> listAdminAnnouncements({int limit = 50}) async {
    final bounded = limit.clamp(1, 100);
    final result = await _api.get(
      'admin/notifications',
      query: {'limit': '$bounded'},
    );
    return _asRows(result);
  }

  @override
  Future<Map<String, dynamic>> sendAdminAnnouncement({
    required String audience,
    int? targetUserId,
    required String title,
    required String body,
  }) async {
    final normalizedTitle = title.trim();
    final normalizedBody = body.trim();
    if (!const {'all', 'user'}.contains(audience) ||
        (audience == 'user' && (targetUserId == null || targetUserId <= 0)) ||
        normalizedTitle.isEmpty ||
        normalizedTitle.length > 200 ||
        normalizedBody.isEmpty ||
        normalizedBody.length > 3000) {
      throw ArgumentError('Duyuru bilgileri geçersiz.');
    }
    return _asMap(
      await _api.post('admin/notifications', body: {
        'audience': audience,
        if (audience == 'user') 'user_id': targetUserId,
        'title': normalizedTitle,
        'body': normalizedBody,
      }),
      'Duyuru gönderme yanıtı geçersiz.',
    );
  }

  @override
  Future<List<Map<String, dynamic>>> listConversations({int? userId}) async {
    final result = await _api.get(
      'messages/conversations',
      query: userId == null ? null : {'user_id': '$userId'},
    );
    return _asRows(result);
  }

  @override
  Future<Map<String, dynamic>> getUser(int userId) async {
    if (userId <= 0) throw ArgumentError('Geçerli kullanıcı kimliği gerekli.');
    return _asMap(
      await _api.get('users/$userId'),
      'Kullanıcı yanıtı geçersiz.',
    );
  }

  @override
  Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    final normalized = query.trim();
    if (normalized.isEmpty) return const [];
    final result = await _api.get('users', query: {'q': normalized});
    return _asRows(result);
  }

  @override
  Future<List<Map<String, dynamic>>> listMessages(int otherUserId) async {
    if (otherUserId <= 0) throw ArgumentError('Geçerli kullanıcı kimliği gerekli.');
    final result = await _api.get(
      'messages',
      query: {'with_user_id': '$otherUserId'},
    );
    return _asRows(result);
  }

  @override
  Future<void> markConversationRead(int otherUserId) async {
    if (otherUserId <= 0) throw ArgumentError('Geçerli kullanıcı kimliği gerekli.');
    await _api.post('messages/read', body: {'with_user_id': otherUserId});
  }

  @override
  Future<int> sendMessage({
    required int receiverId,
    required String body,
  }) async {
    final normalized = body.trim();
    if (receiverId <= 0 || normalized.isEmpty || normalized.length > 5000) {
      throw ArgumentError('Geçerli alıcı ve 1-5000 karakterlik mesaj gerekli.');
    }
    final result = _asMap(
      await _api.post('messages', body: {
        'receiver_id': receiverId,
        'body': normalized,
      }),
      'Mesaj gönderme yanıtı geçersiz.',
    );
    final id = int.tryParse('${result['id'] ?? ''}');
    if (id == null || id <= 0) {
      throw const FormatException('Sunucu mesaj kimliği döndürmedi.');
    }
    return id;
  }

  @override
  Future<void> editMessage({
    required int messageId,
    required String body,
  }) async {
    final normalized = body.trim();
    if (messageId <= 0 || normalized.isEmpty || normalized.length > 5000) {
      throw ArgumentError('Geçerli mesaj ve 1-5000 karakterlik içerik gerekli.');
    }
    await _api.post('messages/$messageId/edit', body: {'body': normalized});
  }

  @override
  Future<void> deleteMessage(int messageId) async {
    if (messageId <= 0) throw ArgumentError('Geçerli mesaj kimliği gerekli.');
    await _api.delete('messages/$messageId');
  }

  @override
  Future<List<Map<String, dynamic>>> listRegionalMessages(int roomId) async {
    if (roomId <= 0) throw ArgumentError('Geçerli bölgesel oda gerekli.');
    final result = await _api.get(
      'regional/messages',
      query: {'room_id': '$roomId'},
    );
    return _asRows(result);
  }

  @override
  Future<void> sendRegionalMessage({
    required int roomId,
    required String body,
  }) async {
    final normalized = body.trim();
    if (roomId <= 0 || normalized.isEmpty || normalized.length > 2000) {
      throw ArgumentError('Geçerli bölgesel oda ve mesaj gerekli.');
    }
    await _api.post('regional/messages', body: {
      'room_id': roomId,
      'body': normalized,
    });
  }

  @override
  Future<List<Map<String, dynamic>>> listLiveSessions() async {
    final result = await _api.get('live');
    final rows = result is List
        ? result
        : result is Map && result['lives'] is List
            ? result['lives'] as List
            : const <dynamic>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<Map<String, dynamic>> getLiveChat(int liveId) async {
    if (liveId <= 0) throw ArgumentError('Geçerli canlı yayın kimliği gerekli.');
    return _asMap(
      await _api.get('live/$liveId/chat'),
      'Canlı sohbet yanıtı geçersiz.',
    );
  }

  @override
  Future<void> sendLiveChatMessage({
    required int liveId,
    required String body,
  }) async {
    final normalized = body.trim();
    if (liveId <= 0 || normalized.isEmpty || normalized.length > 1000) {
      throw ArgumentError('Geçerli canlı yayın ve 1-1000 karakterlik mesaj gerekli.');
    }
    await _api.post('live/$liveId/chat', body: {'body': normalized});
  }

  @override
  Future<Map<String, dynamic>> getLiveIceServers() async =>
      _asMap(await _api.get('live/ice-servers'), 'ICE sunucusu yanıtı geçersiz.');

  @override
  Future<Map<String, dynamic>> startLiveSession({
    required String title,
    required String hostPeerId,
  }) async =>
      _asMap(
        await _api.post('live', body: {
          'title': title,
          'host_peer_id': hostPeerId,
        }),
        'Canlı yayın başlatma yanıtı geçersiz.',
      );

  @override
  Future<Map<String, dynamic>> joinLiveSession(
    int liveId, {
    required String peerId,
  }) async =>
      _asMap(
        await _api.post('live/$liveId/join', body: {'peer_id': peerId}),
        'Canlı katılım yanıtı geçersiz.',
      );

  @override
  Future<Map<String, dynamic>> getLivePeers(int liveId) async =>
      _asMap(await _api.get('live/$liveId/peers'), 'Canlı izleyici yanıtı geçersiz.');

  @override
  Future<Map<String, dynamic>> getLiveSignals(
    int liveId, {
    required String peerId,
  }) async =>
      _asMap(
        await _api.get('live/$liveId/signals', query: {'peer_id': peerId}),
        'Canlı sinyal yanıtı geçersiz.',
      );

  @override
  Future<void> sendLiveSignal(
    int liveId, {
    required String fromPeer,
    required String toPeer,
    required String kind,
    required Map<String, dynamic> payload,
  }) async {
    await _api.post('live/$liveId/signal', body: {
      'from_peer': fromPeer,
      'to_peer': toPeer,
      'kind': kind,
      'payload': payload,
    });
  }

  @override
  Future<void> heartbeatLiveSession(
    int liveId, {
    required String peerId,
  }) async {
    await _api.post('live/$liveId/heartbeat', body: {'peer_id': peerId});
  }

  @override
  Future<void> leaveLiveSession(
    int liveId, {
    required String peerId,
  }) async {
    await _api.post('live/$liveId/leave', body: {'peer_id': peerId});
  }

  @override
  Future<void> stopLiveSession(int liveId) async {
    await _api.post('live/$liveId/stop');
  }

  List<Map<String, dynamic>> _asRows(dynamic value) {
    final rows = value is List
        ? value
        : value is Map && value['data'] is List
            ? value['data'] as List
            : const <dynamic>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Map<String, dynamic> _asMap(dynamic value, String message) {
    if (value is! Map) throw FormatException(message);
    return Map<String, dynamic>.from(value);
  }
}
