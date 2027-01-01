/// Domain-facing operations for BEN Connect.
///
/// Presentation code uses named operations so endpoint paths and serialized
/// payload keys remain owned by this Connect adapter.
abstract interface class ConnectRepositoryContract {

  Future<List<Map<String, dynamic>>> listAdminAnnouncements({int limit = 50});

  Future<List<Map<String, dynamic>>> listAdminMapAds({int limit = 100});

  Future<int> createAdminMapAd({
    required String businessName,
    required String category,
    required String address,
    required String description,
    required double latitude,
    required double longitude,
    String imageUrl = '',
    String websiteUrl = '',
    required DateTime endsAt,
  });

  Future<void> setAdminMapAdStatus(int campaignId, String status);


  Future<Map<String, dynamic>> sendAdminAnnouncement({
    required String audience,
    int? targetUserId,
    required String title,
    required String body,
  });

  Future<List<Map<String, dynamic>>> listConversations({int? userId});

  Future<Map<String, dynamic>> getUser(int userId);

  Future<List<Map<String, dynamic>>> searchUsers(String query);

  Future<List<Map<String, dynamic>>> listMessages(
    int otherUserId, {
    int? beforeId,
    int limit = 50,
  });

  Future<void> markConversationRead(int otherUserId);

  Future<int> sendMessage({
    required int receiverId,
    required String body,
  });

  Future<void> editMessage({
    required int messageId,
    required String body,
  });

  Future<void> deleteMessage(int messageId);

  Future<List<Map<String, dynamic>>> listRegionalMessages(int roomId);

  Future<void> sendRegionalMessage({
    required int roomId,
    required String body,
  });
}
