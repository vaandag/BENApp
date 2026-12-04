import '../../../models/memory.dart';
import '../../memories/domain/memory_repository_contract.dart';
import '../../social/domain/social_repository_contract.dart';

/// A partial result remains useful when one discovery source is unavailable.
final class DiscoverySearchResult {
  const DiscoverySearchResult({
    required this.users,
    required this.memories,
    this.failedSources = const <String>[],
  });

  final List<Map<String, dynamic>> users;
  final List<Memory> memories;

  /// Domain sources which failed independently: social and/or memories.
  final List<String> failedSources;

  bool get hasFailures => failedSources.isNotEmpty;
  bool get isCompletelyUnavailable => failedSources.length == 2;

  static const empty = DiscoverySearchResult(
    users: <Map<String, dynamic>>[],
    memories: <Memory>[],
  );
}

final class _SearchOutcome<T> {
  const _SearchOutcome.success(this.value) : failed = false;
  _SearchOutcome.failure()
      : value = null,
        failed = true;

  final T? value;
  final bool failed;
}

/// Coordinates cross-domain search without taking ownership of either domain's data.
///
/// Social and Memory searches settle independently. A timeout or server error
/// in one domain never discards valid results from the other domain.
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
    final normalized = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.length < 2 || limit <= 0) {
      return DiscoverySearchResult.empty;
    }
    final safeLimit = limit.clamp(1, 100).toInt();

    final outcomes = await Future.wait<Object>([
      _settle<List<Map<String, dynamic>>>(
        () => _social.searchUsers(normalized),
      ),
      _settle<List<Memory>>(
        () => _memories.list(
          query: normalized,
          scope: 'discover',
          limit: safeLimit,
        ),
      ),
    ]);

    final usersOutcome =
        outcomes[0] as _SearchOutcome<List<Map<String, dynamic>>>;
    final memoriesOutcome = outcomes[1] as _SearchOutcome<List<Memory>>;

    final seenUserIds = <int>{};
    final users = (usersOutcome.value ?? const <Map<String, dynamic>>[])
        .where((user) {
          final id = int.tryParse('${user['id'] ?? ''}');
          if (id == null || id <= 0 || id == excludeUserId) return false;
          return seenUserIds.add(id);
        })
        .take(safeLimit)
        .map((user) => Map<String, dynamic>.unmodifiable(user))
        .toList(growable: false);

    final seenMemoryIds = <String>{};
    final memories = (memoriesOutcome.value ?? const <Memory>[])
        .where((memory) {
          final id = memory.id.trim();
          if (id.isEmpty || memory.isExpired) return false;
          return seenMemoryIds.add(id);
        })
        .take(safeLimit)
        .toList(growable: false);

    return DiscoverySearchResult(
      users: List.unmodifiable(users),
      memories: List.unmodifiable(memories),
      failedSources: List.unmodifiable([
        if (usersOutcome.failed) 'social',
        if (memoriesOutcome.failed) 'memories',
      ]),
    );
  }

  Future<_SearchOutcome<T>> _settle<T>(Future<T> Function() request) async {
    try {
      return _SearchOutcome<T>.success(await request());
    } catch (_) {
      return _SearchOutcome<T>.failure();
    }
  }
}
