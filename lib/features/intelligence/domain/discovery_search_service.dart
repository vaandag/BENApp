import '../../../models/memory.dart';
import '../../memories/domain/memory_repository_contract.dart';
import '../../social/domain/social_repository_contract.dart';

/// Combined discovery results across BEN Social and BEN Memory.
final class DiscoverySearchResult {
  const DiscoverySearchResult({
    required this.users,
    required this.memories,
  });

  final List<Map<String, dynamic>> users;
  final List<Memory> memories;

  static const empty = DiscoverySearchResult(
    users: <Map<String, dynamic>>[],
    memories: <Memory>[],
  );
}

/// Coordinates cross-domain search without taking ownership of either domain's data.
final class DiscoverySearchService {
  const DiscoverySearchService({
    required SocialRepositoryContract socialRepository,
    required MemoryRepositoryContract memoryRepository,
  })  : _social = socialRepository,
        _memories = memoryRepository;

  final SocialRepositoryContract _social;
  final MemoryRepositoryContract _memories;

  Future<DiscoverySearchResult> search(
    String query, {
    int? excludeUserId,
    int limit = 50,
  }) async {
    final normalized = query.trim();
    if (normalized.length < 2 || limit <= 0) {
      return DiscoverySearchResult.empty;
    }

    final results = await Future.wait<Object>([
      _social.searchUsers(normalized),
      _memories.list(
        query: normalized,
        scope: 'discover',
        limit: limit,
      ),
    ]);

    final users = results[0] as List<Map<String, dynamic>>;
    final memories = results[1] as List<Memory>;

    return DiscoverySearchResult(
      users: List.unmodifiable(users.where(
        (user) => excludeUserId == null ||
            int.tryParse('${user['id']}') != excludeUserId,
      )),
      memories: List.unmodifiable(memories),
    );
  }
}
