/// Runs MapLibre screen-coordinate projections in bounded batches.
///
/// The native map bridge should not receive hundreds of simultaneous
/// toScreenLocation calls when a dense viewport is visible. Results retain
/// input order, while one failed point is isolated from the rest.
abstract final class WorldMapProjectionBatch {
  static const defaultBatchSize = 32;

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
          try {
            return await projectOne(item);
          } catch (_) {
            return null;
          }
        }),
      );
      results.addAll(batch);
    }

    return List<R?>.unmodifiable(results);
  }
}
