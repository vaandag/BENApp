import '../../../models/memory.dart';
import '../../../models/memory_collection.dart';

/// Account-scoped collection operations backed by the BEN API.
abstract interface class CollectionRepositoryContract {
  Future<List<MemoryCollection>> list();

  Future<MemoryCollection> create({
    required String name,
    String? description,
  });

  Future<void> update(MemoryCollection collection);

  Future<void> delete(String collectionId);

  Future<List<Memory>> listMemories({
    required String collectionId,
    int limit = 100,
    int? beforeId,
  });

  Future<void> addMemory({
    required String collectionId,
    required String memoryId,
  });

  Future<void> removeMemory({
    required String collectionId,
    required String memoryId,
  });

  /// Idempotently imports legacy on-device collections for the active account.
  ///
  /// The API only attaches memories it can verify belong to [userId]. Legacy
  /// local IDs are also checked against server client_id after sync completes.
  Future<void> importLegacyCollections({
    required int userId,
    required List<MemoryCollection> collections,
    required List<Memory> memories,
  });
}
