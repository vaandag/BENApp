/// Social domain operations used by discovery and public profile experiences.
abstract interface class SocialRepositoryContract {
  Future<List<Map<String, dynamic>>> searchUsers(String query);

  Future<Map<String, dynamic>> getUser(
    int userId, {
    int? viewerId,
  });

  Future<Map<String, dynamic>> followUser({
    required int followerId,
    required int followingId,
  });

  Future<Map<String, dynamic>> updateOwnProfile({
    required String username,
    required String bio,
    required String avatarUrl,
    required String bioFont,
    required int bioColor,
  });

  Future<Map<String, dynamic>> getProgression();

  Future<List<Map<String, dynamic>>> listClans({
    String query = '',
    String scope = 'all',
  });

  Future<Map<String, dynamic>> createClan({
    required String name,
    required String description,
    required String category,
    required String joinPolicy,
  });

  Future<Map<String, dynamic>> getClan(int clanId);

  Future<Map<String, dynamic>> joinClan(int clanId);

  Future<void> leaveClan(int clanId);
  Future<void> closeClan(int clanId);

  Future<List<Map<String, dynamic>>> listClanMessages(int clanId);

  Future<int> sendClanMessage({
    required int clanId,
    required String body,
  });

  Future<List<Map<String, dynamic>>> listClanRequests(int clanId);

  Future<void> reviewClanRequest({
    required int clanId,
    required int userId,
    required String decision,
  });

  Future<void> removeClanMember({
    required int clanId,
    required int userId,
  });
  Future<void> setClanMemberRole({
    required int clanId,
    required int userId,
    required String role,
  });


  Future<List<Map<String, dynamic>>> listMemoryComments(int memoryId);

  Future<int> createComment({
    required int memoryId,
    required String body,
    int? parentCommentId,
  });

  Future<void> editComment({required int commentId, required String body});

  Future<Map<String, dynamic>> toggleCommentLike(int commentId);

  Future<void> deleteComment(int commentId);
}
