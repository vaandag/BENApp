import '../../../models/memory.dart';

/// Filters the device-wide local cache before it is exposed as an offline feed.
///
/// Local storage may outlive an authenticated session. Unowned legacy records,
/// another account's records, private journal entries and expired stories must
/// never leak into the active account's offline discovery surface.
final class LocalMemoryVisibility {
  const LocalMemoryVisibility._();

  static List<Memory> ownedByAccount({
    required Iterable<Memory> memories,
    required int? userId,
  }) {
    if (userId == null || userId <= 0) return const <Memory>[];
    return memories
        .where((memory) => memory.ownerId == userId)
        .toList(growable: false);
  }

  static List<Memory> offlineFeed({
    required Iterable<Memory> memories,
    required int? userId,
  }) => ownedByAccount(memories: memories, userId: userId)
      .where((memory) => !memory.isJournalEntry && !memory.isExpired)
      .toList(growable: false);
}
