import '../../../core/network/api_client.dart';
import '../../../models/memory.dart';
import '../../../models/memory_collection.dart';
import '../../memories/data/php_memory_repository.dart';
import '../domain/collection_repository_contract.dart';

final class ApiCollectionRepository implements CollectionRepositoryContract {
  ApiCollectionRepository(this._api);

  final ApiClient _api;
  late final PhpMemoryRepository _memoryParser = PhpMemoryRepository(_api);

  @override
  Future<List<MemoryCollection>> list() async {
    final response = await _api.get('collections');
    if (response is! List) {
      throw const FormatException('BEN koleksiyon listesi geçersiz.');
    }
    return response
        .whereType<Map>()
        .map((row) => MemoryCollection.fromJson(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  @override
  Future<MemoryCollection> create({
    required String name,
    String? description,
  }) async {
    final response = await _api.post('collections', body: {
      'name': name.trim(),
      'description': description?.trim(),
    });
    final row = response is Map ? response['collection'] : null;
    if (row is! Map) {
      throw const FormatException('BEN koleksiyon oluşturma yanıtı geçersiz.');
    }
    return MemoryCollection.fromJson(Map<String, dynamic>.from(row));
  }

  @override
  Future<void> update(MemoryCollection collection) async {
    final id = int.tryParse(collection.id);
    if (id == null || id <= 0) throw ArgumentError('Sunucu koleksiyon kimliği geçersiz.');
    await _api.post('collections/$id', body: {
      'name': collection.name.trim(),
      'description': collection.description?.trim(),
      'is_favorite': collection.isFavorite,
    });
  }

  @override
  Future<void> delete(String collectionId) async {
    final id = int.tryParse(collectionId);
    if (id == null || id <= 0) throw ArgumentError('Sunucu koleksiyon kimliği geçersiz.');
    await _api.delete('collections/$id');
  }

  @override
  Future<List<Memory>> listMemories({
    required String collectionId,
    int limit = 100,
    int? beforeId,
  }) async {
    final id = int.tryParse(collectionId);
    if (id == null || id <= 0 || limit < 1 || limit > 100 ||
        (beforeId != null && beforeId <= 0)) {
      throw ArgumentError('Koleksiyon anı sorgusu geçersiz.');
    }
    final response = await _api.get(
      'collections/$id/memories',
      query: {
        'limit': '$limit',
        if (beforeId != null) 'before_id': '$beforeId',
      },
    );
    if (response is! List) {
      throw const FormatException('BEN koleksiyon anıları yanıtı geçersiz.');
    }
    return response
        .whereType<Map>()
        .map(_memoryParser.memoryFromApiJson)
        .toList(growable: false);
  }

  @override
  Future<void> addMemory({
    required String collectionId,
    required String memoryId,
  }) async {
    final id = int.tryParse(collectionId);
    if (id == null || id <= 0 || memoryId.trim().isEmpty) {
      throw ArgumentError('Koleksiyon veya anı kimliği geçersiz.');
    }
    await _api.post('collections/$id/memories', body: {'memory_id': memoryId.trim()});
  }

  @override
  Future<void> removeMemory({
    required String collectionId,
    required String memoryId,
  }) async {
    final collection = int.tryParse(collectionId);
    final memory = int.tryParse(memoryId);
    if (collection == null || collection <= 0 || memory == null || memory <= 0) {
      throw ArgumentError('Koleksiyon veya anı kimliği geçersiz.');
    }
    await _api.delete('collections/$collection/memories/$memory');
  }

  @override
  Future<void> importLegacyCollections({
    required int userId,
    required List<MemoryCollection> collections,
    required List<Memory> memories,
  }) async {
    if (userId <= 0) throw ArgumentError('Aktarım için oturum açmış bir hesap gerekli.');
    if (collections.isEmpty) return;

    final payload = <Map<String, dynamic>>[];
    for (final collection in collections.take(100)) {
      final memoryIds = memories
          .where((memory) =>
              memory.ownerId == userId &&
              memory.entryFormat == 'post' &&
              memory.collectionIds.contains(collection.id))
          .map((memory) => memory.id)
          .toSet()
          .take(500)
          .toList(growable: false);

      payload.add({
        'legacy_id': collection.id,
        'name': collection.name,
        'description': collection.description,
        'is_favorite': collection.isFavorite,
        'memory_ids': memoryIds,
      });
    }

    if (payload.isEmpty) return;
    await _api.post(
      'collections/import',
      retrySafe: true,
      body: {'collections': payload},
    );
  }
}
