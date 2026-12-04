import 'world_location.dart';

/// World capability boundary for geographic labels and regional spaces.
abstract interface class WorldRepositoryContract {
  Future<WorldRegion> resolveRegion(double latitude, double longitude);

  Future<RegionalRoom> getOrCreateRegionalRoom(
    double latitude,
    double longitude,
  );
}
