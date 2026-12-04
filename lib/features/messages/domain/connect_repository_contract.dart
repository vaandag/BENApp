import 'notification_feed.dart';

/// Domain-facing operations for BEN Connect.
///
/// Generic requests remain available for existing messaging/notification
/// screens during migration. Live-session operations use named methods so
/// presentation code does not own endpoint paths or payload keys.
abstract interface class ConnectRepositoryContract {
  Future<dynamic> get(String endpoint, {Map<String, String>? query});
  Future<dynamic> post(String endpoint, {Object? body});
  Future<dynamic> delete(String endpoint);

  Future<List<Map<String, dynamic>>> listNotifications({int? userId});

  Future<NotificationFeed> fetchNotificationFeed({
    int afterId = 0,
    int limit = 50,
  });

  Future<int> unreadNotificationCount();

  Future<void> markNotificationRead(int notificationId);

  Future<void> markAllNotificationsRead();

  Future<void> deleteNotification(int notificationId);

  Future<List<Map<String, dynamic>>> listAdminAnnouncements({int limit = 50});

  Future<Map<String, dynamic>> sendAdminAnnouncement({
    required String audience,
    int? targetUserId,
    required String title,
    required String body,
  });

  Future<List<Map<String, dynamic>>> listConversations({int? userId});

  Future<Map<String, dynamic>> getUser(int userId);

  Future<List<Map<String, dynamic>>> searchUsers(String query);

  Future<List<Map<String, dynamic>>> listMessages(int otherUserId);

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

  Future<List<Map<String, dynamic>>> listLiveSessions();
  Future<Map<String, dynamic>> getLiveChat(int liveId);
  Future<void> sendLiveChatMessage({
    required int liveId,
    required String body,
  });
  Future<Map<String, dynamic>> getLiveIceServers();
  Future<Map<String, dynamic>> startLiveSession({
    required String title,
    required String hostPeerId,
  });
  Future<Map<String, dynamic>> joinLiveSession(
    int liveId, {
    required String peerId,
  });
  Future<Map<String, dynamic>> getLivePeers(int liveId);
  Future<Map<String, dynamic>> getLiveSignals(
    int liveId, {
    required String peerId,
  });
  Future<void> sendLiveSignal(
    int liveId, {
    required String fromPeer,
    required String toPeer,
    required String kind,
    required Map<String, dynamic> payload,
  });
  Future<void> heartbeatLiveSession(
    int liveId, {
    required String peerId,
  });
  Future<void> leaveLiveSession(
    int liveId, {
    required String peerId,
  });
  Future<void> stopLiveSession(int liveId);
}
