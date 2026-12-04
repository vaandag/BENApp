import 'dart:async';

import 'world_location.dart';
import 'world_repository_contract.dart';

/// Debounces and de-duplicates region lookup from the single MapLibre camera.
///
/// The map screen owns camera events; this World service owns the lookup
/// lifecycle so it can be tested without a native map plugin.
final class WorldRegionResolver {
  WorldRegionResolver({
    required this.repository,
    required this.onResolved,
    this.debounce = const Duration(milliseconds: 650),
  });

  final WorldRepositoryContract repository;
  final void Function(WorldRegion region) onResolved;
  final Duration debounce;

  Timer? _timer;
  int _generation = 0;
  bool _disposed = false;
  _CoordinateBucket? _resolvedBucket;
  _CoordinateBucket? _pendingBucket;
  _CoordinateBucket? _inFlightBucket;
  double _pendingLatitude = 0;
  double _pendingLongitude = 0;

  void onCameraIdle({
    required double latitude,
    required double longitude,
  }) {
    if (_disposed) return;

    final bucket = _CoordinateBucket.fromCoordinates(latitude, longitude);
    if (bucket == null) {
      _invalidatePending();
      return;
    }

    if (bucket == _resolvedBucket) {
      _invalidatePending();
      return;
    }

    if (bucket == _pendingBucket) {
      // Keep the latest exact camera coordinate while preserving the timer.
      _pendingLatitude = latitude;
      _pendingLongitude = longitude;
      return;
    }

    if (bucket == _inFlightBucket) return;

    _timer?.cancel();
    final generation = ++_generation;
    _inFlightBucket = null;
    _pendingBucket = bucket;
    _pendingLatitude = latitude;
    _pendingLongitude = longitude;

    _timer = Timer(debounce, () {
      _timer = null;
      if (_disposed || generation != _generation) return;

      final pending = _pendingBucket;
      if (pending == null) return;
      final requestLatitude = _pendingLatitude;
      final requestLongitude = _pendingLongitude;
      _pendingBucket = null;
      _inFlightBucket = pending;
      unawaited(_resolve(
        generation: generation,
        bucket: pending,
        latitude: requestLatitude,
        longitude: requestLongitude,
      ));
    });
  }

  Future<void> _resolve({
    required int generation,
    required _CoordinateBucket bucket,
    required double latitude,
    required double longitude,
  }) async {
    try {
      final region = await repository.resolveRegion(latitude, longitude);
      if (_disposed || generation != _generation) return;
      _resolvedBucket = bucket;
      _inFlightBucket = null;
      onResolved(region);
    } catch (_) {
      if (_disposed || generation != _generation) return;
      _inFlightBucket = null;
      // Region labels are supplemental; a failed lookup can be retried after
      // the next camera idle event without blocking pins or map navigation.
    }
  }

  void _invalidatePending() {
    _timer?.cancel();
    _timer = null;
    _pendingBucket = null;
    _inFlightBucket = null;
    _generation++;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _invalidatePending();
  }
}

final class _CoordinateBucket {
  const _CoordinateBucket(this.latitude, this.longitude);

  final int latitude;
  final int longitude;

  static _CoordinateBucket? fromCoordinates(
    double latitude,
    double longitude,
  ) {
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      return null;
    }

    // Match the backend's 0.01-degree coordinate cache bucket.
    return _CoordinateBucket(
      (latitude * 100).round(),
      (longitude * 100).round(),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _CoordinateBucket &&
      other.latitude == latitude &&
      other.longitude == longitude;

  @override
  int get hashCode => Object.hash(latitude, longitude);
}
