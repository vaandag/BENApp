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
