/// Optional BEN World editorial and panel-managed map-place capability.
///
/// Public map results are viewport-scoped and contain only active, in-date
/// records. Administrative writes are server-authorized and initially create
/// drafts; the client never assigns publication status during creation.
abstract interface class WorldMapFeaturedPlacesRepositoryContract {
  Future<List<Map<String, dynamic>>> listMapFeaturedPlaces({
    required double south,
    required double west,
    required double north,
    required double east,
  });

  Future<List<Map<String, dynamic>>> listAdminFeaturedPlaces({int limit = 100});

  Future<int> createAdminFeaturedPlace({
    required String title,
    required String kind,
    required String category,
    required String address,
    required String description,
    required double latitude,
    required double longitude,
    String imageUrl = '',
    String actionLabel = '',
    String actionUrl = '',
    required DateTime endsAt,
  });

  Future<void> setAdminFeaturedPlaceStatus(int placeId, String status);
}
