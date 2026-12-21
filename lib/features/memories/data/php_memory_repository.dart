import 'dart:convert';
import '../../../core/network/api_client.dart';
import '../../../core/paging/cursor_page.dart';
import '../../../models/memory.dart';
import '../domain/memory_repository_contract.dart';
import '../domain/memory_map_query.dart';
import '../domain/memory_map_density.dart';
import '../domain/memory_map_repository_contract.dart';

/// PHP API'den gelen anıları uygulamanın domain modeline dönüştürür.
class PhpMemoryRepository
    implements MemoryRepositoryContract, MemoryMapRepositoryContract {
  PhpMemoryRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<Memory>> list({
    String query = '',
    int? userId,
    String scope = 'mine',
    int limit = 50,
    int? beforeId,
  }) async {
    final json = await _api.get('memories', query: {
      'q': query,
      'scope': scope,
      'limit': '$limit',
      if (userId != null) 'user_id': '$userId',
      if (beforeId != null && beforeId > 0) 'before_id': '$beforeId',
    });
    final rows = json is List ? json : (json is Map && json['data'] is List ? json['data'] as List : <dynamic>[]);
    return rows.whereType<Map>().map(_memoryFromJson).toList();
  }

  @override
  Future<CursorPage<Memory>> listPage({
    String query = '',
    int? userId,
    String scope = 'mine',
    int limit = 50,
    int? beforeId,
  }) async {
    if (limit < 1 || limit > 100 || (beforeId != null && beforeId < 1)) {
      throw ArgumentError('Anı sayfalama parametreleri geçersiz.');
    }
    final items = await list(
      query: query,
      userId: userId,
      scope: scope,
      limit: limit,
      beforeId: beforeId,
    );
    return CursorPage<Memory>.fromItems(
      items: items,
      currentCursor: beforeId ?? 0,
      limit: limit,
      cursorOf: (memory) => int.tryParse(memory.id) ?? 0,
    );
  }

  @override
  Future<MemoryMapPage> listMapPage({
    required MemoryMapBounds bounds,
    String postType = 'all',
    String mediaType = 'all',
    int limit = 100,
    int? beforeId,
  }) async {
    if (limit < 1 ||
        limit > 100 ||
        (beforeId != null && beforeId < 1) ||
        !const {'all', 'story', 'memory'}.contains(postType) ||
        !const {'all', 'photo', 'video', 'music', 'location', 'text'}.contains(mediaType)) {
      throw ArgumentError('Harita anı sorgusu parametreleri geçersiz.');
    }

    final result = await _api.get(
      'memories/map',
      query: {
        ...bounds.toQueryParameters(),
        'post_type': postType,
        'media_type': mediaType,
        'limit': '$limit',
        if (beforeId != null) 'before_id': '$beforeId',
      },
    );
    if (result is! Map || result['items'] is! List) {
      throw const FormatException('BEN harita anı yanıtı geçersiz.');
    }

    final items = (result['items'] as List)
        .whereType<Map>()
        .map(_memoryFromJson)
        .toList(growable: false);
    final totalCount = _integer(result['total_count']);
    final cursor = _integer(result['next_cursor']);
    final hasMore = result['has_more'] == true || result['has_more'] == 1;

    return MemoryMapPage(
      items: items,
      totalCount: totalCount,
      nextCursor: cursor > 0
          ? cursor
          : (items.isEmpty ? beforeId ?? 0 : int.tryParse(items.last.id) ?? 0),
      hasMore: hasMore,
    );
  }

  @override
  Future<MemoryMapDensity> listDensity({
    required MemoryMapBounds bounds,
    String postType = 'all',
    String mediaType = 'all',
    required double cellSize,
    int limit = 240,
  }) async {
    if (!cellSize.isFinite ||
        cellSize < 0.001 ||
        cellSize > 1.0 ||
        limit < 1 ||
        limit > 300 ||
        !const {'all', 'story', 'memory'}.contains(postType) ||
        !const {'all', 'photo', 'video', 'music', 'location', 'text'}.contains(mediaType)) {
      throw ArgumentError('Harita yoğunluk sorgusu parametreleri geçersiz.');
    }
    final result = await _api.get(
      'memories/map-density',
      query: {
        ...bounds.toQueryParameters(),
        'post_type': postType,
        'media_type': mediaType,
        'cell_size': cellSize.toStringAsFixed(6),
        'limit': '$limit',
      },
    );
    if (result is! Map || result['cells'] is! List) {
      throw const FormatException('BEN harita yoğunluk yanıtı geçersiz.');
    }
    final cells = (result['cells'] as List)
        .whereType<Map>()
        .map((row) => MemoryMapDensityCell.fromJson(
              Map<String, dynamic>.from(row),
            ))
        .toList(growable: false);
    return MemoryMapDensity(
      cells: cells,
      totalCount: _integer(result['total_count']),
    );
  }

  /// Load one memory for notification deep links. The API re-checks expiry,
  /// privacy and block rules before returning the content.
  @override
  Future<Memory?> getById(int id) async {
    if (id <= 0) return null;
    final result = await _api.get('memories/$id');
    final row = result is Map && result['data'] is Map
        ? result['data'] as Map
        : result;
    if (row is! Map || row['id'] == null) return null;
    return _memoryFromJson(row);
  }

  /// Converts an API row with the shared BEN memory serialization rules.
  Memory memoryFromApiJson(Map row) => _memoryFromJson(row);

  @override
  Future<bool> toggleLike(int memoryId) => _toggleReaction(memoryId, 'like');

  @override
  Future<bool> toggleSave(int memoryId) => _toggleReaction(memoryId, 'save');

  Future<bool> _toggleReaction(int memoryId, String action) async {
    if (memoryId <= 0) throw ArgumentError('Geçerli anı kimliği gerekli.');
    final result = await _api.post('memories/$memoryId/$action');
    if (result is Map && result['active'] is bool) {
      return result['active'] as bool;
    }
    throw const FormatException('Anı tepkisi sunucu tarafından doğrulanamadı.');
  }

  @override
  Future<void> deleteById(int id) async {
    if (id <= 0) throw ArgumentError('Geçerli anı kimliği gerekli.');
    await _api.delete('memories/$id');
  }

  @override
  Future<void> update(Memory memory) async {
    final id = int.tryParse(memory.id);
    if (id == null || id <= 0 || memory.ownerId == null) {
      throw ArgumentError('Sunucuya kayıtlı geçerli anı gerekli.');
    }
    final title = memory.title?.trim() ?? '';
    if (title.isEmpty || title.length > 160 || (memory.text ?? '').length > 10000) {
      throw ArgumentError('Anı başlığı veya metni geçersiz.');
    }
    if (!const {'public', 'followers', 'private'}.contains(memory.privacy)) {
      throw ArgumentError('Anı gizlilik seçimi geçersiz.');
    }
    if (memory.tags.length > 12 || memory.tags.any((tag) => tag.length > 32)) {
      throw ArgumentError('Anı etiketleri geçersiz.');
    }
    await _api.post('memories/$id/edit', body: {
      'title': title,
      'body': memory.text ?? '',
      'privacy': memory.privacy,
      'tags': memory.tags,
      'text_card_style': memory.textCardStyle,
    });
  }

  @override
  Future<int?> create(Memory memory, {int? userId, String? clientId}) async {
    final result = await _api.post('memories', retrySafe: clientId != null, body: {
        if (userId != null) 'user_id': userId,
        if (clientId != null && clientId.trim().isNotEmpty) 'client_id': clientId.trim(),
        'title': memory.title ?? _typeTitle(memory.type),
        'place': memory.hasLocation ? '${memory.latitude},${memory.longitude}' : '',
        'body': memory.text ?? memory.description ?? '',
        'type': memory.type.name,
        if (memory.mediaUrl != null) 'media_url': memory.mediaUrl,
        'privacy': memory.privacy,
        'post_type': memory.postType,
        'text_card_style': memory.textCardStyle,
        'entry_format': memory.entryFormat,
        if (memory.expiresAt != null) 'expires_at': memory.expiresAt!.toIso8601String(),
        if (memory.latitude != null) 'lat': memory.latitude,
        if (memory.longitude != null) 'lng': memory.longitude,
        if (memory.locationAccuracy != null) 'location_accuracy': memory.locationAccuracy,
        if (memory.locationCapturedAt != null)
          'location_captured_at': memory.locationCapturedAt!.toUtc().toIso8601String(),
        'tags': memory.tags,
      });
    if (result is Map) return int.tryParse('${result['id']}');
    return null;
  }

  Memory _memoryFromJson(Map row) {
    // The PHP API's SELECT m.* response exposes the database column as
    // `media_type`; accept `type` too for older/alternate API responses.
    final rawType = (row['type'] ?? row['media_type'] ?? 'text').toString();
    final type = MemoryType.values.where((e) => e.name == rawType).firstOrNull ?? MemoryType.text;
    final lat = _number(row['lat']);
    final lng = _number(row['lng']);
    final mediaUrl = row['media_url']?.toString();
    return Memory(
      id: row['id'].toString(), ownerId: int.tryParse('${row['user_id'] ?? row['owner_id'] ?? ''}'), ownerUsername: row['username']?.toString(), ownerAvatarUrl: row['avatar_url']?.toString(), type: type,
      title: row['title']?.toString(),
      tags: _tags(row['tags']),
      mediaUrl: mediaUrl,
      video: type == MemoryType.video ? mediaUrl : null,
      music: type == MemoryType.music ? mediaUrl : null,
      text: row['body']?.toString(),
      description: row['place']?.toString(),
      privacy: row['privacy']?.toString() ?? 'public',
      textCardStyle: row['text_card_style']?.toString() ?? 'paper',
      entryFormat: row['entry_format']?.toString() ?? 'post',
      postType: row['post_type']?.toString() ?? 'memory',
      expiresAt: DateTime.tryParse(row['expires_at']?.toString() ?? ''),
      latitude: lat,
      longitude: lng,
      locationAccuracy: _number(row['location_accuracy']),
      locationCapturedAt: DateTime.tryParse(
        row['location_captured_at']?.toString() ?? '',
      ),
      isFavorite: row['liked'] == true || row['liked'] == 1, isPinned: row['saved'] == true || row['saved'] == 1,
      likesCount: _integer(row['likes_count']),
      commentsCount: _integer(row['comments_count']),
      savesCount: _integer(row['saves_count']),
      createdAt:
 DateTime.tryParse(row['created_at']?.toString() ?? '') ?? DateTime.now(),
    );
  }
  List<String> _tags(Object? value) {
    if (value is List) {
      return value.whereType<String>().toList(growable: false);
    }
    if (value is String && value.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(value);
        if (decoded is List) {
          return decoded.whereType<String>().toList(growable: false);
        }
      } catch (_) {
        // Malformed legacy rows simply have no tags.
      }
    }
    return const <String>[];
  }

  int _integer(Object? value) => value is num ? value.toInt() : int.tryParse(value?.toString() ?? '') ?? 0;
  double? _number(Object? value) => value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');
  String _typeTitle(MemoryType type) => '${type.name[0].toUpperCase()}${type.name.substring(1)} anısı';
}
