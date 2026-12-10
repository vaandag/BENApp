import 'memory_map_query.dart';

/// Optional spatial-query capability implemented by the remote Memory adapter.
abstract interface class MemoryMapRepositoryContract {
  Future<MemoryMapPage> listMapPage({
    required MemoryMapBounds bounds,
    String postType = 'all',
    int limit = 100,
    int? beforeId,
  });
}
