/// Small, typed snapshot used by the profile's live badge preview.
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
  });

  final int xp;
  final int level;
  final int earnedBadges;
  final int totalBadges;
  final double progress;
  final List<ProgressionBadgePreview> badges;

  static int _readInt(Object? value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    return int.tryParse('${value ?? ''}') ?? fallback;
  }

  factory ProgressionPreview.fromJson(Map<String, dynamic> json) {
    final rawBadges = json['badges'];
    final badges = rawBadges is List
        ? rawBadges.whereType<Map>().map((raw) {
            final badge = Map<String, dynamic>.from(raw);
            return ProgressionBadgePreview(
              id: '${badge['id'] ?? ''}'.trim(),
              name: '${badge['name'] ?? ''}'.trim(),
              earned: badge['earned'] == true,
              description: '${badge['description'] ?? ''}'.trim(),
              current: _readInt(badge['current']),
              target: _readInt(badge['target']),
              progress: (badge['progress'] is num
                  ? (badge['progress'] as num).toDouble()
                  : 0.0).clamp(0.0, 1.0).toDouble(),
            );
          }).where((badge) => badge.id.isNotEmpty && badge.name.isNotEmpty).toList()
        : <ProgressionBadgePreview>[];

    final rawProgress = json['progress'];
    final progress = rawProgress is num
        ? rawProgress.toDouble().clamp(0.0, 1.0).toDouble()
        : 0.0;

    return ProgressionPreview(
      xp: _readInt(json['xp']),
      level: _readInt(json['level'], fallback: 1)
          .clamp(1, 1 << 30)
          .toInt(),
      earnedBadges: _readInt(
        json['earned_badges'],
        fallback: badges.where((badge) => badge.earned).length,
      ),
      totalBadges: _readInt(
        json['total_badges'],
        fallback: badges.length,
      ),
      progress: progress,
      badges: badges,
    );
  }
}
