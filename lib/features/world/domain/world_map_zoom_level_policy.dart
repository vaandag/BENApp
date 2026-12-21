/// Coordinates the hand-off between city-scale density and street-level pins.
abstract final class WorldMapZoomLevelPolicy {
  /// Density remains readable while memory clusters begin to appear.
  static const double densityFadeStartZoom = 12.8;
  static const double densityEndZoom = 14.25;

  /// Memory cards begin replacing the city-scale density presentation.
  static const double memoryClusterStartZoom = 13.5;

  /// At street scale, clusters expand into their original memory pins.
  static const double individualMemoryPinsStartZoom = 15.0;

  static bool shouldLoadMemoryDensity(double zoom) =>
      zoom.isFinite && zoom <= densityEndZoom;

  static bool shouldProjectMemoryClusters(double zoom) =>
      zoom.isFinite && zoom > memoryClusterStartZoom;

  static bool shouldShowIndividualMemoryPins(double zoom) =>
      zoom.isFinite && zoom >= individualMemoryPinsStartZoom;

  /// Fades city density behind the actionable clusters during the hand-off.
  static double memoryDensityOpacity(double zoom) {
    if (!zoom.isFinite || zoom >= densityEndZoom) return 0;
    if (zoom <= densityFadeStartZoom) return 1;

    return ((densityEndZoom - zoom) /
            (densityEndZoom - densityFadeStartZoom))
        .clamp(0.0, 1.0)
        .toDouble();
  }
}
