import 'memory_map_query.dart';
import 'memory_map_density.dart';

/// Optional spatial-query capability implemented by the remote Memory adapter.
abstract interface class MemoryMapRepositoryContract {
  Future<MemoryMapPage> listMapPage({
    required MemoryMapBounds bounds,
    String postType = 'all',
    String mediaType = 'all',
    int limit = 100,
    int? beforeId,
  });

  Future<MemoryMapDensity> listDensity({
    required MemoryMapBounds bounds,
    String postType = 'all',
    String mediaType = 'all',
    required double cellSize,
    int limit = 240,
  });
}
