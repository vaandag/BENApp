import '../../../core/paging/cursor_page.dart';
import '../../../models/memory.dart';

/// Platform-facing contract for remote memory operations.
///
/// Presentation code depends on this domain boundary rather than a specific
/// transport adapter. Local drafts/offline cache remain a separate concern.
abstract interface class MemoryRepositoryContract {
  Future<List<Memory>> list({
    String query = '',
    int? userId,
    String scope = 'mine',
    int limit = 50,
    int? beforeId,
  });

  Future<CursorPage<Memory>> listPage({
    String query = '',
    int? userId,
    String scope = 'mine',
    int limit = 50,
    int? beforeId,
  });

  Future<Memory?> getById(int id);

  Future<void> deleteById(int id);

  Future<void> update(Memory memory);

  Future<bool> toggleLike(int memoryId);

  Future<bool> toggleSave(int memoryId);

  Future<int?> create(
    Memory memory, {
    int? userId,
    String? clientId,
  });
}
