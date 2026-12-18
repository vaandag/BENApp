import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/progression/data/api_progression_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('Progression reads the authenticated rank API into a typed summary', () async {
    final api = ApiClient(
      client: MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/rank');
        return http.Response(
          jsonEncode({
            'ok': true,
            'xp': 650,
            'level': 2,
            'base_xp': 500,
            'next_xp': 1000,
            'progress': 0.3,
            'earned_badges': 2,
            'total_badges': 12,
            'counts': {'memories': 4, 'stories': 1, 'comments': 2},
            'xp_breakdown': {'memories': 400, 'stories': 40, 'comments': 30},
            'badges': [
              {
                'id': 'first_memory',
                'name': 'İlk Anı',
                'description': 'İlk kalıcı anını paylaş.',
                'current': 4,
                'target': 1,
                'earned': true,
                'progress': 1,
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );

    try {
      final summary = await ApiProgressionRepository(api).getProgression();
      expect(summary.xp, 650);
      expect(summary.level, 2);
      expect(summary.baseXp, 500);
      expect(summary.nextXp, 1000);
      expect(summary.progress, closeTo(.3, .000001));
      expect(summary.counts['memories'], 4);
      expect(summary.xpBreakdown['comments'], 30);
      expect(summary.badges.single.id, 'first_memory');
      expect(summary.badges.single.earned, isTrue);
    } finally {
      await api.close();
    }
  });

  test('Progression rejects a malformed rank response', () async {
    final api = ApiClient(
      client: MockClient((request) async => http.Response(
            jsonEncode({'unexpected': true}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          )),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      await expectLater(
        ApiProgressionRepository(api).getProgression(),
        throwsA(isA<FormatException>()),
      );
    } finally {
      await api.close();
    }
  });
}
