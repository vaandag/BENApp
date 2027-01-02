/// Social domain operations used by discovery and public profile experiences.
abstract interface class SocialRepositoryContract {
  Future<List<Map<String, dynamic>>> searchUsers(String query);

  Future<Map<String, dynamic>> getUser(
    int userId, {
    int? viewerId,
  });

  Future<List<Map<String, dynamic>>> listFollowers(int userId);

  Future<List<Map<String, dynamic>>> listFollowing(int userId);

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



  Future<Map<String, dynamic>> getClanActivities(int clanId);

  Future<List<Map<String, dynamic>>> listClanMapEvents({
    required double south,
    required double west,
    required double north,
    required double east,
  });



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
  });

  Future<void> updateClanEventRsvp({
    required int clanId,
    required int eventId,
    required String status,
  });

  Future<void> cancelClanEvent({required int clanId, required int eventId});

  Future<void> markClanEventAttended({
    required int clanId,
    required int eventId,
    required int userId,
  });

  Future<int> createClanMission({
    required int clanId,
    required String title,
    required String description,
    required int targetCount,
    required DateTime endsAt,
    String? locationName,
    double? latitude,
    double? longitude,
  });

  Future<Map<String, dynamic>> contributeToClanMission({
    required int clanId,
    required int missionId,
    double? latitude,
    double? longitude,
    double? accuracy,
  });

  Future<void> cancelClanMission({required int clanId, required int missionId});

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
