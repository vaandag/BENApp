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
}
