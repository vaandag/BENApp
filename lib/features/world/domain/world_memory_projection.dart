import '../../../models/memory.dart';

/// Projects authorized, geolocated memories into the BEN World map layer.
///
/// Memory remains the canonical record. This class does not copy or persist
/// memories; it only selects valid map candidates for the World presentation.
final class WorldMemoryProjection {
  const WorldMemoryProjection._();

  static List<Memory> locatedMemories(Iterable<Memory> memories) {
    return List<Memory>.unmodifiable(
      memories.where(_isMappable),
    );
  }

  static bool _isMappable(Memory memory) {
    if (!memory.hasLocation || memory.isExpired) return false;

    final latitude = memory.latitude!;
    final longitude = memory.longitude!;

    return latitude.isFinite &&
        longitude.isFinite &&
        latitude >= -90 &&
        latitude <= 90 &&
        longitude >= -180 &&
        longitude <= 180;
  }
}
