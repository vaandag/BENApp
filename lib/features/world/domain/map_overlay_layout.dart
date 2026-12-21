/// Screen-space placement for every BEN World map overlay.
///
/// Geographic data stays canonical. This engine only arranges rendered
/// overlays after MapLibre has projected their coordinates to screen pixels.
/// New panel-managed layers can join by supplying a kind, footprint and
/// priority; they automatically participate in the same collision system.
enum WorldMapOverlayKind {
  memory,
  sponsored,
  communityEvent,
  density,
  place,
  custom,
}

/// Describes which point of a rendered marker must touch its map coordinate.
enum WorldMapOverlayAnchor {
  /// The rendered widget is centered on the projected geographic point.
  center,

  /// The bottom-center pin tip is placed on the projected geographic point.
  bottomCenter,
}

/// Shared pixel geometry for map widgets and their collision footprints.
///
/// Keep widget dimensions and candidate dimensions tied to these values so
/// the painted pin tip cannot drift away from the layout engine's anchor.
abstract final class WorldMapOverlayGeometry {
  static const memoryPinWidth = 92.0;
  static const memoryCardHeight = 106.0;
  static const memoryTailWidth = 22.0;
  static const memoryTailHeight = 16.0;
  static const memoryPinHeight =
      memoryCardHeight + memoryTailHeight - 4.0;

  static const featuredPlacePinWidth = 78.0;
  static const featuredPlaceBodyHeight = 76.0;
  static const featuredPlaceTailWidth = 18.0;
  static const featuredPlaceTailHeight = 16.0;
  static const featuredPlacePinHeight =
      featuredPlaceBodyHeight + featuredPlaceTailHeight - 2.0;

  static const sponsoredPinWidth = 64.0;
  static const sponsoredBodyWidth = 58.0;
  static const sponsoredBodyHeight = 66.0;
  static const sponsoredTailWidth = 16.0;
  static const sponsoredTailHeight = 12.0;
  static const sponsoredPinHeight =
      sponsoredBodyHeight + sponsoredTailHeight - 2.0;

  static const communityEventPinWidth = 58.0;
  static const communityEventPinHeight = 72.0;
  static const communityEventTailWidth = 16.0;
  static const communityEventTailHeight = 14.0;
}


/// Keeps map markers legible across zoom levels without detaching their
/// geographic anchor. The overlay layout and widgets use the same scale.
abstract final class WorldMapPinScalePolicy {
  static double scaleForZoom(double zoom) {
    if (!zoom.isFinite) return .9;
    if (zoom <= 13.5) return .82;
    if (zoom < 15.5) {
      return .82 + (.94 - .82) * ((zoom - 13.5) / 2);
    }
    if (zoom < 17.5) {
      return .94 + (1.02 - .94) * ((zoom - 15.5) / 2);
    }
    if (zoom < 19) {
      return 1.02 + (1.05 - 1.02) * ((zoom - 17.5) / 1.5);
    }
    return 1.05;
  }

  /// Combines the zoom's natural grouping radius with the actual marker
  /// footprint, so large cards enter a cluster before they visibly collide.
  static double clusterRadiusForFootprint({
    required double zoomRadius,
    required double markerWidth,
    required double markerHeight,
    double spacing = 8,
  }) {
    if (!zoomRadius.isFinite ||
        !markerWidth.isFinite ||
        !markerHeight.isFinite ||
        !spacing.isFinite ||
        zoomRadius <= 0 ||
        markerWidth <= 0 ||
        markerHeight <= 0 ||
        spacing < 0) {
      throw ArgumentError('Kümeleme ölçüleri geçerli olmalı.');
    }
    final largestFootprint =
        markerWidth > markerHeight ? markerWidth : markerHeight;
    final footprintRadius = largestFootprint * .56 + spacing;
    final radius = zoomRadius > footprintRadius
        ? zoomRadius
        : footprintRadius;
    return radius.clamp(58.0, 108.0).toDouble();
  }
}


/// Builds deterministic overlay identities from a sorted set of member IDs.
/// API ordering changes therefore do not recreate an otherwise unchanged
/// cluster and restart its position animation.
abstract final class WorldMapOverlayIdentity {
  static String stableKey(String prefix, Iterable<String> memberKeys) {
    final normalizedPrefix = prefix.trim();
    final members = memberKeys
        .map((key) => key.trim())
        .where((key) => key.isNotEmpty)
        .toList()
      ..sort();
    if (normalizedPrefix.isEmpty || members.isEmpty) {
      throw ArgumentError('Harita işaretçisi için tür ve üye kimliği gerekli.');
    }
    return '$normalizedPrefix:${members.join('|')}';
  }

  /// Event IDs are only unique inside their source feed (clan or public World).
  /// Keep the source in the overlay identity so equal numeric IDs cannot
  /// collide when the feeds are rendered together.
  static String stableEventKey(Iterable<(String, String)> eventIds) {
    final qualifiedIds = eventIds.map((event) {
      final source = event.$1.trim().toLowerCase();
      final id = event.$2.trim();
      if (source.isEmpty || id.isEmpty) {
        throw ArgumentError('Etkinlik işaretçisi için kaynak ve kimlik gerekli.');
      }
      return '$source:$id';
    }).toList(growable: false);
    return stableKey('event', qualifiedIds);
  }
}

final class WorldMapOverlayCandidate<T> {
  const WorldMapOverlayCandidate({
    required this.key,
    required this.kind,
    required this.value,
    required this.anchorX,
    required this.anchorY,
    required this.width,
    required this.height,
    required this.priority,
    this.anchor = WorldMapOverlayAnchor.center,
    this.maxDisplacement = 112,
  });

  final String key;
  final WorldMapOverlayKind kind;
  final T value;
  final double anchorX;
  final double anchorY;
  final double width;
  final double height;
  final int priority;
  final WorldMapOverlayAnchor anchor;
  final double maxDisplacement;

  double get anchorOffsetX => width / 2;
  double get anchorOffsetY => switch (anchor) {
        WorldMapOverlayAnchor.center => height / 2,
        WorldMapOverlayAnchor.bottomCenter => height,
      };

  /// The preferred center of the widget rectangle for an exact map anchor.
  double get preferredCenterX => anchorX + width / 2 - anchorOffsetX;
  double get preferredCenterY => anchorY + height / 2 - anchorOffsetY;
}

final class WorldMapOverlayViewport {
  const WorldMapOverlayViewport({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final double left;
  final double top;
  final double right;
  final double bottom;

  bool get isValid =>
      left.isFinite &&
      top.isFinite &&
      right.isFinite &&
      bottom.isFinite &&
      right > left &&
      bottom > top;
}

final class WorldMapOverlayPlacement<T> {
  const WorldMapOverlayPlacement({
    required this.candidate,
    required this.centerX,
    required this.centerY,
    required this.hasCollision,
  });

  final WorldMapOverlayCandidate<T> candidate;
  final double centerX;
  final double centerY;
  final bool hasCollision;

  double get anchorX => candidate.anchorX;
  double get anchorY => candidate.anchorY;
  double get width => candidate.width;
  double get height => candidate.height;

  /// Where the rendered marker's anchor currently sits on screen.
  double get renderedAnchorX =>
      centerX - width / 2 + candidate.anchorOffsetX;
  double get renderedAnchorY =>
      centerY - height / 2 + candidate.anchorOffsetY;

  bool get isDisplaced =>
      (renderedAnchorX - anchorX) * (renderedAnchorX - anchorX) +
          (renderedAnchorY - anchorY) * (renderedAnchorY - anchorY) >
      1;
}

/// Deterministic priority placement with bounded radial alternatives.
///
/// Higher-priority content keeps the true projected coordinate whenever
/// possible. Lower-priority overlays move into the nearest free pocket and
/// can render a subtle leader line back to their geographic anchor. If a
/// viewport is genuinely saturated, all items are retained and the least
/// overlapping fallback is returned instead of silently dropping content.
final class WorldMapOverlayLayout {
  const WorldMapOverlayLayout._();

  static List<WorldMapOverlayPlacement<T>> layout<T>(
    Iterable<WorldMapOverlayCandidate<T>> input, {
    required WorldMapOverlayViewport viewport,
    double spacing = 10,
  }) {
    if (!viewport.isValid ||
        !spacing.isFinite ||
        spacing < 0) {
      throw ArgumentError('Harita görünüm alanı ve aralık geçerli olmalı.');
    }

    final candidates = input.toList(growable: false);
    for (final candidate in candidates) {
      if (candidate.key.trim().isEmpty ||
          !candidate.anchorX.isFinite ||
          !candidate.anchorY.isFinite ||
          !candidate.width.isFinite ||
          !candidate.height.isFinite ||
          !candidate.maxDisplacement.isFinite ||
          candidate.width <= 0 ||
          candidate.height <= 0 ||
          candidate.maxDisplacement < 0) {
        throw ArgumentError('Harita katmanı için geçerli konum ve boyut gerekli.');
      }
    }

    final ordered = candidates.indexed.toList()
      ..sort((a, b) {
        final priority = b.$2.priority.compareTo(a.$2.priority);
        if (priority != 0) return priority;
        final key = a.$2.key.compareTo(b.$2.key);
        return key != 0 ? key : a.$1.compareTo(b.$1);
      });

    // A candidate can only collide with another placement whose centre is
    // within the sum of their half-footprints plus spacing. Using the largest
    // candidate footprint as the cell size means every possible collision
    // is contained in the current or one of the eight neighbouring buckets.
    var maximumWidth = 1.0;
    var maximumHeight = 1.0;
    for (final candidate in candidates) {
      if (candidate.width > maximumWidth) maximumWidth = candidate.width;
      if (candidate.height > maximumHeight) maximumHeight = candidate.height;
    }
    final cellWidth = maximumWidth + spacing;
    final cellHeight = maximumHeight + spacing;
    final placedByCell =
        <(int, int), List<WorldMapOverlayPlacement<T>>>{};
    final placed = <WorldMapOverlayPlacement<T>>[];
    for (final entry in ordered) {
      final candidate = entry.$2;
      final minimumX = viewport.left + candidate.width / 2;
      final maximumX = viewport.right - candidate.width / 2;
      final minimumY = viewport.top + candidate.height / 2;
      final maximumY = viewport.bottom - candidate.height / 2;
      final canFit = minimumX <= maximumX && minimumY <= maximumY;

      double clampX(double value) => canFit
          ? value.clamp(minimumX, maximumX).toDouble()
          : (viewport.left + viewport.right) / 2;
      double clampY(double value) => canFit
          ? value.clamp(minimumY, maximumY).toDouble()
          : (viewport.top + viewport.bottom) / 2;

      final baseX = clampX(candidate.preferredCenterX);
      final baseY = clampY(candidate.preferredCenterY);
      final options = <(double, double)>[(baseX, baseY)];
      final footprint = (candidate.width > candidate.height
              ? candidate.width
              : candidate.height) /
          2;
      final firstRadius = footprint + spacing + 8;
      final step = (footprint * .5).clamp(20.0, 32.0).toDouble();
      final directionOffset = _stableDirectionOffset(candidate.key);

      for (var ring = 0; ring < 5; ring++) {
        final radius = firstRadius + step * ring;
        if (radius > candidate.maxDisplacement) break;
        for (var direction = 0; direction < 8; direction++) {
          final angle = (direction + directionOffset) * 0.7853981633974483;
          options.add((
            clampX(baseX + _cos(angle) * radius),
            clampY(baseY + _sin(angle) * radius),
          ));
        }
      }

      var bestX = baseX;
      var bestY = baseY;
      var bestPenalty = double.infinity;
      var foundFreePosition = false;

      for (final option in options) {
        final x = option.$1;
        final y = option.$2;
        final collisionPenalty = _collisionPenalty(
          x,
          y,
          candidate.width,
          candidate.height,
          placedByCell,
          spacing,
          cellWidth,
          cellHeight,
        );
        final displacementX = x - candidate.preferredCenterX;
        final displacementY = y - candidate.preferredCenterY;
        final displacement = displacementX * displacementX +
            displacementY * displacementY;
        final score = collisionPenalty * 10000 + displacement;

        if (collisionPenalty == 0) {
          bestX = x;
          bestY = y;
          foundFreePosition = true;
          break;
        }
        if (score < bestPenalty) {
          bestPenalty = score;
          bestX = x;
          bestY = y;
        }
      }

      final placement = WorldMapOverlayPlacement<T>(
        candidate: candidate,
        centerX: bestX,
        centerY: bestY,
        hasCollision: !foundFreePosition && placed.isNotEmpty,
      );
      placed.add(placement);
      final bucketX = (placement.centerX / cellWidth).floor();
      final bucketY = (placement.centerY / cellHeight).floor();
      (placedByCell[(bucketX, bucketY)] ??=
          <WorldMapOverlayPlacement<T>>[]).add(placement);
    }

    return List<WorldMapOverlayPlacement<T>>.unmodifiable(placed);
  }

  static double _collisionPenalty<T>(
    double x,
    double y,
    double width,
    double height,
    Map<(int, int), List<WorldMapOverlayPlacement<T>>> placedByCell,
    double spacing,
    double cellWidth,
    double cellHeight,
  ) {
    var penalty = 0.0;
    final cellX = (x / cellWidth).floor();
    final cellY = (y / cellHeight).floor();
    for (var dx = -1; dx <= 1; dx++) {
      for (var dy = -1; dy <= 1; dy++) {
        final neighbours = placedByCell[(cellX + dx, cellY + dy)];
        if (neighbours == null) continue;
        for (final other in neighbours) {
          final overlapX = width / 2 +
              other.width / 2 +
              spacing -
              (x - other.centerX).abs();
          final overlapY = height / 2 +
              other.height / 2 +
              spacing -
              (y - other.centerY).abs();
          if (overlapX > 0 && overlapY > 0) {
            penalty += overlapX * overlapY;
          }
        }
      }
    }
    return penalty;
  }

  static int _stableDirectionOffset(String key) {
    var hash = 2166136261;
    for (final unit in key.codeUnits) {
      hash = ((hash ^ unit) * 16777619) & 0x7fffffff;
    }
    return hash % 8;
  }

  static double _cos(double value) {
    // The fixed set of eight directions keeps the layout lightweight and
    // avoids introducing a math dependency into this small projection layer.
    const values = <double>[
      1,
      .7071067811865476,
      0,
      -.7071067811865476,
      -1,
      -.7071067811865476,
      0,
      .7071067811865476,
    ];
    final index = ((value / .7853981633974483).round() % 8 + 8) % 8;
    return values[index];
  }

  static double _sin(double value) {
    const values = <double>[
      0,
      .7071067811865476,
      1,
      .7071067811865476,
      0,
      -.7071067811865476,
      -1,
      -.7071067811865476,
    ];
    final index = ((value / .7853981633974483).round() % 8 + 8) % 8;
    return values[index];
  }
}
