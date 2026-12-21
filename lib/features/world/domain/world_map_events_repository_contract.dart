/// Independent public BEN WORLD event API capability.
///
/// Clan activities remain in SocialRepositoryContract. This contract covers
/// only public, moderated World Events and their map/RSVP lifecycle.
abstract interface class WorldMapEventsRepositoryContract {
  Future<List<Map<String, dynamic>>> listMapWorldEvents({
    required double south,
    required double west,
    required double north,
    required double east,
    String? category,
  });

  Future<Map<String, dynamic>> getWorldEvent(int eventId);

  Future<int> createWorldEvent({
    required String title,
    required String description,
    required String category,
    required String locationName,
    required double latitude,
    required double longitude,
    required DateTime startsAt,
    required DateTime endsAt,
    int? capacity,
  });

  Future<void> editWorldEvent({
    required int eventId,
    required String title,
    required String description,
    required String category,
    required String locationName,
    required double latitude,
    required double longitude,
    required DateTime startsAt,
    required DateTime endsAt,
    int? capacity,
  });

  Future<String> updateWorldEventRsvp({
    required int eventId,
    required String status,
  });

  Future<void> cancelWorldEvent(int eventId);

  Future<List<Map<String, dynamic>>> listWorldEventChatMessages(
    int eventId, {
    int? beforeId,
    int limit = 50,
  });

  Future<int> sendWorldEventChatMessage({
    required int eventId,
    required String body,
  });

  Future<List<Map<String, dynamic>>> listAdminWorldEvents({
    String status = 'pending',
    int limit = 100,
  });

  Future<void> setAdminWorldEventStatus({
    required int eventId,
    required String status,
    String moderationNote = '',
  });
}
