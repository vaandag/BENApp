import 'world_place.dart';

/// Optional place-search capability for map implementations that support it.
abstract interface class WorldPlaceSearchRepositoryContract {
  Future<List<WorldPlace>> searchPlaces(String query, {int limit = 8});
}
