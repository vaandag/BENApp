/// Typed snapshot returned by the BEN Progression API.
final class ProgressionBadgePreview {
  const ProgressionBadgePreview({
    required this.id,
    required this.name,
    required this.earned,
    this.description = '',
    this.current = 0,
    this.target = 0,
    this.progress = 0,
  });

  final String id;
  final String name;
  final bool earned;
  final String description;
  final int current;
  final int target;
  final double progress;
}

final class ProgressionPreview {
  const ProgressionPreview({
    required this.xp,
    required this.level,
    required this.earnedBadges,
    required this.totalBadges,
    required this.progress,
    required this.badges,
    this.baseXp = 0,
    this.nextXp = 0,
    this.counts = const <String, int>{},
    this.xpBreakdown = const <String, int>{},
  });

  final int xp;
  final int level;
  final int earnedBadges;
  final int totalBadges;
  final double progress;
  final List<ProgressionBadgePreview> badges;
  final int baseXp;
  final int nextXp;
  final Map<String, int> counts;
  final Map<String, int> xpBreakdown;

  static int _readInt(Object? value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  static Map<String, int> _readIntMap(Object? value) {
    if (value is! Map) return const <String, int>{};
    return Map<String, int>.unmodifiable({
      for (final entry in value.entries)
        if (entry.key is String) entry.key as String: _readInt(entry.value),
    });
  }

  factory ProgressionPreview.fromJson(Map<String, dynamic> json) {
    final rawBadges = json['badges'];
    final badges = rawBadges is List
        ? rawBadges.whereType<Map>().map((raw) {
            final badge = Map<String, dynamic>.from(raw);
            final rawProgress = badge['progress'];
            return ProgressionBadgePreview(
              id: (badge['id'] ?? '').toString().trim(),
              name: (badge['name'] ?? '').toString().trim(),
              earned: badge['earned'] == true || badge['earned'] == 1,
              description: (badge['description'] ?? '').toString().trim(),
              current: _readInt(badge['current']),
              target: _readInt(badge['target']),
              progress: (rawProgress is num ? rawProgress.toDouble() : 0.0)
                  .clamp(0.0, 1.0)
                  .toDouble(),
            );
          }).where((badge) => badge.id.isNotEmpty && badge.name.isNotEmpty).toList()
        : <ProgressionBadgePreview>[];

    final rawProgress = json['progress'];
    final earnedFallback = badges.where((badge) => badge.earned).length;
    return ProgressionPreview(
      xp: _readInt(json['xp']),
      level: _readInt(json['level'], fallback: 1).clamp(1, 1 << 30).toInt(),
      earnedBadges: _readInt(json['earned_badges'], fallback: earnedFallback),
      totalBadges: _readInt(json['total_badges'], fallback: badges.length),
      progress: (rawProgress is num ? rawProgress.toDouble() : 0.0)
          .clamp(0.0, 1.0)
          .toDouble(),
      badges: List<ProgressionBadgePreview>.unmodifiable(badges),
      baseXp: _readInt(json['base_xp']),
      nextXp: _readInt(json['next_xp']),
      counts: _readIntMap(json['counts']),
      xpBreakdown: _readIntMap(json['xp_breakdown']),
    );
  }
}
