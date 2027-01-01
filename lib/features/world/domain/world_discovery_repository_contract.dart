/// User-facing BEN World discovery, place and growth operations.
abstract interface class WorldDiscoveryRepositoryContract {
  Future<Map<String, dynamic>> loadRegionFeed({
    required double latitude,
    required double longitude,
  });

  Future<List<Map<String, dynamic>>> listSavedPlaces();
  Future<List<Map<String, dynamic>>> listFollowedPlaces();
  Future<List<Map<String, dynamic>>> listFollowedPlacesFeed({int limit = 100});
  Future<String> savePlace({
    required String name,
    required String displayName,
    required String category,
    required double latitude,
    required double longitude,
  });
  Future<String> followPlace({
    required String name,
    required String displayName,
    required String category,
    required double latitude,
    required double longitude,
  });
  Future<void> removeSavedPlace(String placeKey);
  Future<void> unfollowPlace(String placeKey);

  Future<void> followRegion({
    required String region,
    required String country,
  });
  Future<void> unfollowRegion({
    required String region,
    required String country,
  });
  Future<List<Map<String, dynamic>>> listFollowedRegions();

  Future<List<Map<String, dynamic>>> listPublicCollections({int limit = 24});
  Future<Map<String, dynamic>> getSharedCollection(String shareSlug);
  Future<String?> setCollectionPublic({
    required String collectionId,
    required bool isPublic,
  });

  Future<Map<String, dynamic>> getDiscoveryTasks();
  Future<void> trackEvent({
    required String eventName,
    String sessionId = '',
    String platform = 'unknown',
    Map<String, dynamic> properties = const {},
  });
  Future<Map<String, dynamic>> getGrowthMetrics({int days = 30});
}
