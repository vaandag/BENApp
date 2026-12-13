import 'package:flutter_test/flutter_test.dart';
import 'package:benapp/features/progression/domain/progression_preview.dart';

void main() {
  group('ProgressionPreview', () {
    test('reads actual XP, level and backend badge definitions', () {
      final preview = ProgressionPreview.fromJson({
        'xp': 533,
        'level': 2,
        'progress': 0.066,
        'earned_badges': 4,
        'total_badges': 10,
        'badges': [
          {'id': 'first_memory', 'name': 'İlk Anı', 'earned': true},
          {'id': 'memory_10', 'name': 'Anı Avcısı', 'earned': false},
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
      expect(preview.badges.map((badge) => badge.name), [
        'İlk Anı',
        'Anı Avcısı',
        'Anı Mimarı',
        'İlk Story',
        'Sohbete Katıl',
      ]);
      expect(preview.badges.first.earned, isTrue);
      expect(preview.badges[1].earned, isFalse);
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
