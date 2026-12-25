import 'dart:async';

/// Runs MapLibre screen-coordinate projections in bounded batches.
///
/// The native map bridge should not receive hundreds of simultaneous
/// toScreenLocation calls when a dense viewport is visible. Results retain
/// input order, while one failed point is isolated from the rest.
abstract final class WorldMapProjectionBatch {
  static const defaultBatchSize = 32;
  static const settledViewportProjectionLimit = 300;
  // Keep the complete authorized viewport visible while the camera moves.
  // Native bridge concurrency is still globally bounded by defaultBatchSize.
  static const gestureProjectionLimit = settledViewportProjectionLimit;

  // This permit pool is shared by every layer so concurrent refreshes cannot
  // multiply the native map bridge load (for example, 32 x ads + 32 x events).
  static int _activeProjections = 0;
  static final List<Completer<void>> _projectionWaiters =
      <Completer<void>>[];

  static Future<void> _acquireProjectionPermit() {
    if (_activeProjections < defaultBatchSize) {
      _activeProjections++;
      return Future<void>.value();
    }
    final waiter = Completer<void>();
    _projectionWaiters.add(waiter);
    return waiter.future;
  }

  static void _releaseProjectionPermit() {
    if (_projectionWaiters.isNotEmpty) {
      _projectionWaiters.removeAt(0).complete();
    } else {
      _activeProjections--;
    }
  }

  static Future<List<R?>> project<T, R>(
    Iterable<T> values,
    Future<R?> Function(T value) projectOne, {
    int batchSize = defaultBatchSize,
  }) async {
    if (batchSize < 1) {
      throw ArgumentError.value(batchSize, 'batchSize', 'Must be positive.');
    }

    final items = values.toList(growable: false);
    if (items.isEmpty) return List<R?>.empty(growable: false);

    final results = <R?>[];
    for (var start = 0; start < items.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, items.length).toInt();
      final batch = await Future.wait(
        items.getRange(start, end).map((item) async {
          await _acquireProjectionPermit();
          try {
            return await projectOne(item);
          } catch (_) {
            return null;
          } finally {
            _releaseProjectionPermit();
          }
        }),
      );
      results.addAll(batch);
    }

    return List<R?>.unmodifiable(results);
  }
}
