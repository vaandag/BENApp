import 'dart:convert';

import '../../../core/network/api_client.dart';
import '../domain/connect_repository_contract.dart';

/// BEN API adapter. Endpoint names and serialized payloads remain backward
/// compatible; presentation code uses the named live-session operations.
final class ApiConnectRepository implements ConnectRepositoryContract {
  const ApiConnectRepository(this._api);

  final ApiClient _api;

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
  Future<List<Map<String, dynamic>>> listAdminMapAds({int limit = 100}) async {
    final bounded = limit.clamp(1, 200);
    final result = await _api.get(
      'admin/map-ads',
      query: {'limit': '$bounded'},
    );
    return _asRows(result);
  }

  @override
  Future<int> createAdminMapAd({
    required String businessName,
    required String category,
    required String address,
    required String description,
    required double latitude,
    required double longitude,
    String imageUrl = '',
    String websiteUrl = '',
    required DateTime endsAt,
  }) async {
    if (businessName.trim().isEmpty ||
        category.trim().isEmpty ||
        address.trim().isEmpty ||
        description.trim().isEmpty ||
        !latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 || latitude > 90 ||
        longitude < -180 || longitude > 180 ||
        !endsAt.isAfter(DateTime.now())) {
      throw ArgumentError('Harita reklamı bilgileri geçersiz.');
    }
    final result = _asMap(
      await _api.post('admin/map-ads', body: {
        'business_name': businessName.trim(),
        'category': category.trim(),
        'address': address.trim(),
        'description': description.trim(),
        'lat': latitude,
        'lng': longitude,
        'image_url': imageUrl.trim(),
        'website_url': websiteUrl.trim(),
        // The API and SQLite compare campaign dates in UTC.
        // Sending a local timestamp without its offset makes an active ad
        // appear scheduled in the future on UTC servers.
        'starts_at': DateTime.now().toUtc().toIso8601String(),
        'ends_at': endsAt.toUtc().toIso8601String(),
      }),
      'Harita reklamı oluşturma yanıtı geçersiz.',
    );
    final id = int.tryParse('${result['id'] ?? ''}');
    if (id == null || id <= 0) {
      throw const FormatException('Sunucu reklam kimliği döndürmedi.');
    }
    return id;
  }

  @override
  Future<void> setAdminMapAdStatus(int campaignId, String status) async {
    if (campaignId <= 0 ||
        !const {'draft', 'active', 'paused', 'ended'}.contains(status)) {
      throw ArgumentError('Harita reklamı durumu geçersiz.');
    }
    await _api.post('admin/map-ads/$campaignId/status', body: {'status': status});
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
  Future<List<Map<String, dynamic>>> listMessages(
    int otherUserId, {
    int? beforeId,
    int limit = 50,
  }) async {
    if (otherUserId <= 0 ||
        limit < 1 ||
        limit > 100 ||
        (beforeId != null && beforeId <= 0)) {
      throw ArgumentError('Mesaj sayfalama bilgisi geçersiz.');
    }
    final result = await _api.get(
      'messages',
      query: {
        'with_user_id': '$otherUserId',
        'limit': '$limit',
        if (beforeId != null) 'before_id': '$beforeId',
      },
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
    if (receiverId <= 0 || normalized.isEmpty || utf8.encode(normalized).length > 5000) {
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
    if (messageId <= 0 || normalized.isEmpty || utf8.encode(normalized).length > 5000) {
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

  List<Map<String, dynamic>> _asRows(dynamic value) {
    final rows = value is List
        ? value
        : value is Map && value['items'] is List
            ? value['items'] as List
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
