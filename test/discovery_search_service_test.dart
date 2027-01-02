import 'package:benapp/features/intelligence/domain/discovery_search_service.dart';
import 'package:benapp/core/paging/cursor_page.dart';
import 'package:benapp/features/memories/domain/memory_repository_contract.dart';
import 'package:benapp/features/social/domain/social_repository_contract.dart';
import 'package:benapp/models/memory.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeSocialRepository implements SocialRepositoryContract {
  List<Map<String, dynamic>> users = const [];
  String? lastQuery;
  int calls = 0;
  bool shouldFail = false;

  @override
  Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    calls++;
    if (shouldFail) throw StateError('Social unavailable');
    lastQuery = query;
    return users;
  }

  @override
  Future<Map<String, dynamic>> getUser(int userId, {int? viewerId}) async =>
      <String, dynamic>{'id': userId};

  @override
  Future<List<Map<String, dynamic>>> listFollowers(int userId) async => const [];

  @override
  Future<List<Map<String, dynamic>>> listFollowing(int userId) async => const [];

  @override
  Future<Map<String, dynamic>> followUser({
    required int followerId,
    required int followingId,
  }) async => <String, dynamic>{'active': true};

  @override
  Future<Map<String, dynamic>> updateOwnProfile({
    required String username,
    required String bio,
    required String avatarUrl,
    required String bioFont,
    required int bioColor,
  }) async => {'id': 1, 'username': username};

  @override
  Future<List<Map<String, dynamic>>> listClans({
    String query = '',
    String scope = 'all',
  }) async => const [];

  @override
  Future<Map<String, dynamic>> createClan({
    required String name,
    required String description,
    required String category,
    required String joinPolicy,
  }) async => {'id': 1, 'name': name};

  @override
  Future<Map<String, dynamic>> getClan(int clanId) async => {'id': clanId};

  @override
  Future<Map<String, dynamic>> joinClan(int clanId) async =>
      {'status': 'active'};

  @override
  Future<void> leaveClan(int clanId) async {}

  @override
  Future<void> closeClan(int clanId) async {}

  @override
  Future<List<Map<String, dynamic>>> listClanMessages(int clanId) async =>
      const [];

  @override
  Future<int> sendClanMessage({
    required int clanId,
    required String body,
  }) async => 1;

  @override
  Future<List<Map<String, dynamic>>> listClanRequests(int clanId) async =>
      const [];

  @override
  Future<void> reviewClanRequest({
    required int clanId,
    required int userId,
    required String decision,
  }) async {}

  @override
  Future<void> removeClanMember({
    required int clanId,
    required int userId,
  }) async {}

  @override
  Future<void> setClanMemberRole({
    required int clanId,
    required int userId,
    required String role,
  }) async {}



  @override
  Future<List<Map<String, dynamic>>> listClanMapEvents({
    required double south,
    required double west,
    required double north,
    required double east,
  }) async => const [];

  @override
  Future<Map<String, dynamic>> getClanActivities(int clanId) async =>
      {'events': <Map<String, dynamic>>[], 'missions': <Map<String, dynamic>>[]};

  @override
  Future<int> createClanEvent({
    required int clanId,
    required String title,
    required String description,
    required String locationName,
    required double latitude,
    required double longitude,
    required DateTime startsAt,
    required DateTime endsAt,
    int? capacity,
  }) async => 1;

  @override
  Future<void> updateClanEventRsvp({
    required int clanId,
    required int eventId,
    required String status,
  }) async {}

  @override
  Future<void> cancelClanEvent({required int clanId, required int eventId}) async {}

  @override
  Future<void> markClanEventAttended({
    required int clanId,
    required int eventId,
    required int userId,
  }) async {}

  @override
  Future<int> createClanMission({
    required int clanId,
    required String title,
    required String description,
    required int targetCount,
    required DateTime endsAt,
    String? locationName,
    double? latitude,
    double? longitude,
  }) async => 1;

  @override
  Future<Map<String, dynamic>> contributeToClanMission({
    required int clanId,
    required int missionId,
    double? latitude,
    double? longitude,
    double? accuracy,
  }) async => {'progress_count': 1, 'target_count': 3, 'status': 'active'};

  @override
  Future<void> cancelClanMission({required int clanId, required int missionId}) async {}

  @override
  Future<List<Map<String, dynamic>>> listMemoryComments(int memoryId) async => const [];

  @override
  Future<int> createComment({required int memoryId, required String body, int? parentCommentId}) async => 1;

  @override
  Future<void> editComment({required int commentId, required String body}) async {}

  @override
  Future<Map<String, dynamic>> toggleCommentLike(int commentId) async => {'active': true};

  @override
  Future<void> deleteComment(int commentId) async {}
}

final class _FakeMemoryRepository implements MemoryRepositoryContract {
  List<Memory> memories = const [];
  String? lastQuery;
  String? lastScope;
  int? lastLimit;
  int calls = 0;
  bool shouldFail = false;

  @override
  Future<List<Memory>> list({
    String query = '',
    int? userId,
    String scope = 'mine',
    int limit = 50,
    int? beforeId,
  }) async {
    calls++;
    if (shouldFail) throw StateError('Memory unavailable');
    lastQuery = query;
    lastScope = scope;
    lastLimit = limit;
    return memories;
  }

  @override
  Future<CursorPage<Memory>> listPage({
    String query = '',
    int? userId,
    String scope = 'mine',
    int limit = 50,
    int? beforeId,
  }) async {
    final rows = await list(
      query: query,
      userId: userId,
      scope: scope,
      limit: limit,
      beforeId: beforeId,
    );
    return CursorPage<Memory>.fromItems(
      items: rows,
      currentCursor: beforeId ?? 0,
      limit: limit,
      cursorOf: (memory) => int.tryParse(memory.id) ?? 0,
    );
  }

  @override
  Future<Memory?> getById(int id) async => null;

  @override
  Future<void> deleteById(int id) async {}

  @override
  Future<void> update(Memory memory) async {}

  @override
  Future<int?> create(Memory memory, {int? userId, String? clientId}) async =>
      null;

  @override
  Future<bool> toggleLike(int memoryId) async => true;

  @override
  Future<bool> toggleSave(int memoryId) async => true;
}

void main() {
  test('search combines users and memories and excludes current user', () async {
    final social = _FakeSocialRepository()
      ..users = [
        {'id': 4, 'username': 'me'},
        {'id': 8, 'username': 'ada'},
      ];
    final memories = _FakeMemoryRepository()
      ..memories = [Memory.text(text: 'Merhaba')];
    final service = DiscoverySearchService(
      socialRepository: social,
      memoryRepository: memories,
    );

    final result = await service.search(
      '  ada  ',
      excludeUserId: 4,
      limit: 20,
    );

    expect(social.lastQuery, 'ada');
    expect(memories.lastQuery, 'ada');
    expect(memories.lastScope, 'discover');
    expect(memories.lastLimit, 20);
    expect(result.users, hasLength(1));
    expect(result.users.single['username'], 'ada');
    expect(result.memories, hasLength(1));
  });

  test('short queries do not issue repository requests', () async {
    final social = _FakeSocialRepository();
    final memories = _FakeMemoryRepository();
    final service = DiscoverySearchService(
      socialRepository: social,
      memoryRepository: memories,
    );

    final result = await service.search(' a ');

    expect(result.users, isEmpty);
    expect(result.memories, isEmpty);
    expect(social.calls, 0);
    expect(memories.calls, 0);
  });

  test('search returns immutable result collections', () async {
    final social = _FakeSocialRepository()
      ..users = [{'id': 7, 'username': 'ben'}];
    final memories = _FakeMemoryRepository()
      ..memories = [Memory.text(text: 'Anı')];
    final service = DiscoverySearchService(
      socialRepository: social,
      memoryRepository: memories,
    );

    final result = await service.search('ben');

    expect(() => result.users.add({'id': 9}), throwsUnsupportedError);
    expect(
      () => result.memories.add(Memory.text(text: 'Başka')),
      throwsUnsupportedError,
    );
  });
  test('one failed discovery domain does not discard the other domain', () async {
    final social = _FakeSocialRepository()..shouldFail = true;
    final memories = _FakeMemoryRepository()
      ..memories = [Memory.text(text: 'Haritada bir anı')];
    final service = DiscoverySearchService(
      socialRepository: social,
      memoryRepository: memories,
    );

    final result = await service.search('harita');

    expect(result.users, isEmpty);
    expect(result.memories, hasLength(1));
    expect(result.failedSources, ['social']);
    expect(result.hasFailures, isTrue);
    expect(result.isCompletelyUnavailable, isFalse);
  });

  test('invalid and repeated user rows are excluded and limits are bounded', () async {
    final social = _FakeSocialRepository()
      ..users = [
        {'id': 4, 'username': 'first'},
        {'id': 4, 'username': 'duplicate'},
        {'id': 0, 'username': 'invalid'},
        {'username': 'missing-id'},
        {'id': 8, 'username': 'second'},
      ];
    final memories = _FakeMemoryRepository();
    final service = DiscoverySearchService(
      socialRepository: social,
      memoryRepository: memories,
    );

    final result = await service.search('people', limit: 1000);

    expect(result.users, hasLength(2));
    expect(result.users.map((user) => user['username']).toList(),
        ['first', 'second']);
    expect(memories.lastLimit, 100);
    expect(result.failedSources, isEmpty);
  });

  test('failed memory search leaves user results available', () async {
    final social = _FakeSocialRepository()
      ..users = [{'id': 9, 'username': 'ben'}];
    final memories = _FakeMemoryRepository()..shouldFail = true;
    final service = DiscoverySearchService(
      socialRepository: social,
      memoryRepository: memories,
    );

    final result = await service.search('ben');

    expect(result.users.single['username'], 'ben');
    expect(result.memories, isEmpty);
    expect(result.failedSources, ['memories']);
  });

}
