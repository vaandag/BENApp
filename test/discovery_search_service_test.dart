import 'package:benapp/features/intelligence/domain/discovery_search_service.dart';
import 'package:benapp/features/memories/domain/memory_repository_contract.dart';
import 'package:benapp/features/social/domain/social_repository_contract.dart';
import 'package:benapp/models/memory.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeSocialRepository implements SocialRepositoryContract {
  List<Map<String, dynamic>> users = const [];
  String? lastQuery;
  int calls = 0;

  @override
  Future<List<Map<String, dynamic>>> searchUsers(String query) async {
    calls++;
    lastQuery = query;
    return users;
  }

  @override
  Future<Map<String, dynamic>> getUser(int userId, {int? viewerId}) async =>
      <String, dynamic>{'id': userId};

  @override
  Future<Map<String, dynamic>> followUser({
    required int followerId,
    required int followingId,
  }) async => <String, dynamic>{'active': true};
}

final class _FakeMemoryRepository implements MemoryRepositoryContract {
  List<Memory> memories = const [];
  String? lastQuery;
  String? lastScope;
  int? lastLimit;
  int calls = 0;

  @override
  Future<List<Memory>> list({
    String query = '',
    int? userId,
    String scope = 'mine',
    int limit = 50,
    int? beforeId,
  }) async {
    calls++;
    lastQuery = query;
    lastScope = scope;
    lastLimit = limit;
    return memories;
  }

  @override
  Future<Memory?> getById(int id) async => null;

  @override
  Future<int?> create(Memory memory, {int? userId, String? clientId}) async =>
      null;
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
}
