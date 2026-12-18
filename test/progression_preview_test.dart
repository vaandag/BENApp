import 'package:flutter_test/flutter_test.dart';
import 'package:benapp/features/progression/domain/progression_preview.dart';

void main() {
  group('ProgressionPreview', () {
    test('reads actual XP, level and backend badge definitions', () {
      final preview = ProgressionPreview.fromJson({
        'xp': 533,
        'level': 2,
        'progress': 0.066,
        'base_xp': 500,
        'next_xp': 1000,
        'counts': {'memories': 3, 'stories': 2},
        'xp_breakdown': {'memories': 300, 'stories': 80},
        'earned_badges': 4,
        'total_badges': 10,
        'badges': [
          {'id': 'first_memory', 'name': 'İlk Anı', 'description': 'İlk kalıcı anı', 'current': 1, 'target': 1, 'progress': 1.0, 'earned': true},
          {'id': 'memory_10', 'name': 'Anı Avcısı', 'description': '10 kalıcı anı', 'current': 3, 'target': 10, 'progress': 0.3, 'earned': false},
          {'id': 'memory_50', 'name': 'Anı Mimarı', 'earned': false},
          {'id': 'first_story', 'name': 'İlk Story', 'earned': true},
          {'id': 'first_comment', 'name': 'Sohbete Katıl', 'earned': true},
        ],
      });

      expect(preview.xp, 533);
      expect(preview.level, 2);
      expect(preview.earnedBadges, 4);
      expect(preview.totalBadges, 10);
      expect(preview.progress, closeTo(0.066, 0.000001));
      expect(preview.baseXp, 500);
      expect(preview.nextXp, 1000);
      expect(preview.counts['memories'], 3);
      expect(preview.xpBreakdown['stories'], 80);
      expect(preview.badges.map((badge) => badge.name), [
        'İlk Anı',
        'Anı Avcısı',
        'Anı Mimarı',
        'İlk Story',
        'Sohbete Katıl',
      ]);
      expect(preview.badges.first.earned, isTrue);
      expect(preview.badges.first.current, 1);
      expect(preview.badges.first.target, 1);
      expect(preview.badges[1].earned, isFalse);
      expect(preview.badges[1].current, 3);
      expect(preview.badges[1].target, 10);
      expect(preview.badges[1].progress, closeTo(0.3, 0.000001));
    });

    test('handles empty or malformed progression safely', () {
      final preview = ProgressionPreview.fromJson({
        'level': 0,
        'progress': 1.7,
        'badges': [
          {'id': '', 'name': 'ignored', 'earned': true},
          {'id': 'valid', 'name': '', 'earned': true},
          'not a badge',
        ],
      });

      expect(preview.xp, 0);
      expect(preview.level, 1);
      expect(preview.earnedBadges, 0);
      expect(preview.totalBadges, 0);
      expect(preview.progress, 1);
      expect(preview.badges, isEmpty);
    });
  });
}
