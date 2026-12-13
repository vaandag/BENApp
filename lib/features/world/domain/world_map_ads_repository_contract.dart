/// Optional BEN World sponsored-placement capability.
abstract interface class WorldMapAdsRepositoryContract {
  Future<List<Map<String, dynamic>>> listMapAds({
    required double south,
    required double west,
    required double north,
    required double east,
  });
}
