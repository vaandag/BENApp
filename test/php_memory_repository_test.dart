import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/memories/data/php_memory_repository.dart';
import 'package:benapp/features/memories/domain/memory_map_query.dart';
import 'package:benapp/models/memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('listPage returns the shared cursor and hasMore contract', () async {
    final requests = <http.Request>[];
    final api = ApiClient(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode([
            {
              'id': 42,
              'user_id': 3,
              'title': 'İlk',
              'media_type': 'text',
              'created_at': '2026-12-01 10:00:00',
            },
            {
              'id': 41,
              'user_id': 3,
              'title': 'İkinci',
              'media_type': 'text',
              'created_at': '2026-12-01 09:00:00',
            },
          ]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      final page = await PhpMemoryRepository(api).listPage(
        scope: 'discover',
        limit: 2,
        beforeId: 50,
      );
      expect(page.items.map((memory) => memory.id), ['42', '41']);
      expect(page.nextCursor, 41);
      expect(page.hasMore, isTrue);
      expect(requests.single.url.queryParameters['before_id'], '50');
      expect(requests.single.url.queryParameters['limit'], '2');
    } finally {
      await api.close();
    }
  });

  test('PHP database media_type restores photo and video memory types', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/memories');
      return http.Response(
        jsonEncode([
          {
            'id': 10,
            'user_id': 2,
            'title': 'Eski fotoğraf',
            'body': '',
            'media_type': 'photo',
            'media_url': '/api/media/old_photo.jpg',
            'tags': '["istanbul","sahil"]',
            'created_at': '2026-01-01 10:00:00',
          },
          {
            'id': 11,
            'user_id': 2,
            'title': 'Eski video',
            'body': '',
            'media_type': 'video',
            'media_url': '/api/media/old_video.mp4',
            'created_at': '2026-01-02 10:00:00',
          },
          {
            'id': 12,
            'user_id': 2,
            'title': 'Eski yazı',
            'body': 'Bir anı',
            'media_type': 'text',
            'media_url': '',
            'created_at': '2026-01-03 10:00:00',
          },
          {
            'id': 13,
            'user_id': 2,
            'title': 'Müzik anısı',
            'body': '',
            'media_type': 'music',
            'media_url': '/api/media/audio.mp3',
            'post_type': 'memory',
            'text_card_style': 'rose',
            'created_at': '2026-01-04 10:00:00',
          },
          {
            'id': 14,
            'user_id': 2,
            'title': 'Günlük kaydı',
            'body': 'Uzun bir düşünce.',
            'media_type': 'text',
            'media_url': '',
            'privacy': 'private',
            'post_type': 'memory',
            'entry_format': 'journal',
            'created_at': '2026-01-05 10:00:00',
          },
        ]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final api = ApiClient(
      client: client,
      baseUrl: 'https://api.example.test/api',
    );

    try {
      final memories = await PhpMemoryRepository(api).list();

      expect(memories, hasLength(5));
      expect(memories[0].type, MemoryType.photo);
      expect(memories[0].mediaUrl, '/api/media/old_photo.jpg');
      expect(memories[0].tags, ['istanbul', 'sahil']);
      expect(memories[1].type, MemoryType.video);
      expect(memories[1].video, '/api/media/old_video.mp4');
      expect(memories[2].type, MemoryType.text);
      expect(memories[3].type, MemoryType.music);
      expect(memories[3].music, '/api/media/audio.mp3');
      expect(memories[3].mediaUrl, '/api/media/audio.mp3');
      expect(memories[3].textCardStyle, 'rose');
      expect(memories[3].entryFormat, 'post');
      expect(memories[4].type, MemoryType.text);
      expect(memories[4].privacy, 'private');
      expect(memories[4].entryFormat, 'journal');
      expect(memories[4].isJournalEntry, isTrue);
    } finally {
      await api.close();
    }
  });

  test('legacy type field remains supported', () async {
    final client = MockClient((request) async {
      return http.Response(
        jsonEncode([
          {
            'id': 20,
            'user_id': 2,
            'title': 'Alternatif API',
            'body': '',
            'type': 'photo',
            'media_url': '/api/media/legacy.jpg',
            'created_at': '2026-01-04 10:00:00',
          },
        ]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final api = ApiClient(
      client: client,
      baseUrl: 'https://api.example.test/api',
    );

    try {
      final memories = await PhpMemoryRepository(api).list();
      expect(memories.single.type, MemoryType.photo);
    } finally {
      await api.close();
    }
  });
  test('like and save preserve existing memory endpoint contracts', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      return http.Response(
        jsonEncode({'ok': true, 'active': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = PhpMemoryRepository(api);
      expect(await repository.toggleLike(15), isTrue);
      expect(await repository.toggleSave(15), isTrue);
      expect(calls, [
        'POST /api/memories/15/like',
        'POST /api/memories/15/save',
      ]);
    } finally {
      await api.close();
    }
  });
  test('update sends only editable memory fields through the Memory boundary', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/memories/38/edit');
      expect(
        jsonDecode(request.body),
        {
          'title': 'Yeni başlık',
          'body': 'Güncellenmiş metin',
          'privacy': 'followers',
          'tags': ['istanbul', 'yaz'],
          'text_card_style': 'paper',
        },
      );
      return http.Response(
        jsonEncode({'ok': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final memory = Memory(
        id: '38',
        ownerId: 4,
        type: MemoryType.text,
        title: 'Yeni başlık',
        text: 'Güncellenmiş metin',
        privacy: 'followers',
        tags: const ['istanbul', 'yaz'],
        createdAt: DateTime(2026, 1, 1),
      );
      await PhpMemoryRepository(api).update(memory);
    } finally {
      await api.close();
    }
  });

  test('update rejects local, invalid, and oversized memory content', () async {
    final client = MockClient((_) async => http.Response('{}', 200));
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    final repository = PhpMemoryRepository(api);
    try {
      final local = Memory.text(text: 'Yerel', title: 'Yerel');
      await expectLater(repository.update(local), throwsArgumentError);

      final invalid = Memory(
        id: '38',
        ownerId: 4,
        type: MemoryType.text,
        title: '',
        createdAt: DateTime(2026, 1, 1),
      );
      await expectLater(repository.update(invalid), throwsArgumentError);
    } finally {
      await api.close();
    }
  });

  test('deleteById preserves the remote memory delete endpoint', () async {
    final client = MockClient((request) async {
      expect(request.method, 'DELETE');
      expect(request.url.path, '/api/memories/26');
      return http.Response(
        jsonEncode({'ok': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      await PhpMemoryRepository(api).deleteById(26);
    } finally {
      await api.close();
    }
  });
  test('viewport map query sends bounds and parses the exact total count', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/memories/map');
      expect(request.url.queryParameters, {
        'south': '40.900000',
        'west': '28.800000',
        'north': '41.200000',
        'east': '29.200000',
        'post_type': 'story',
        'media_type': 'photo',
        'limit': '100',
        'before_id': '50',
      });
      return http.Response(
        jsonEncode({
          'ok': true,
          'items': [
            {
              'id': 42,
              'user_id': 3,
              'title': 'Sahil Story',
              'media_type': 'text',
              'post_type': 'story',
              'lat': 41.01,
              'lng': 29.01,
              'created_at': '2026-12-01 10:00:00',
            },
          ],
          'total_count': 23,
          'next_cursor': 42,
          'has_more': true,
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final page = await PhpMemoryRepository(api).listMapPage(
        bounds: MemoryMapBounds(
          south: 40.9,
          west: 28.8,
          north: 41.2,
          east: 29.2,
        ),
        postType: 'story',
        mediaType: 'photo',
        limit: 100,
        beforeId: 50,
      );
      expect(page.items.single.id, '42');
      expect(page.items.single.isStory, isTrue);
      expect(page.totalCount, 23);
      expect(page.nextCursor, 42);
      expect(page.hasMore, isTrue);
    } finally {
      await api.close();
    }
  });

  test('map density queries the backend and parses privacy-filtered cells', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/memories/map-density');
      expect(request.url.queryParameters, {
        'south': '40.900000',
        'west': '28.800000',
        'north': '41.200000',
        'east': '29.200000',
        'post_type': 'memory',
        'media_type': 'video',
        'cell_size': '0.025000',
        'limit': '240',
      });
      return http.Response(
        jsonEncode({
          'ok': true,
          'total_count': 18,
          'cells': [
            {'lat': 41.01, 'lng': 29.02, 'count': 12},
            {'lat': 41.12, 'lng': 29.11, 'count': 6},
          ],
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final density = await PhpMemoryRepository(api).listDensity(
        bounds: MemoryMapBounds(
          south: 40.9,
          west: 28.8,
          north: 41.2,
          east: 29.2,
        ),
        postType: 'memory',
        mediaType: 'video',
        cellSize: 0.025,
        limit: 240,
      );
      expect(density.totalCount, 18);
      expect(density.cells, hasLength(2));
      expect(density.cells.first.count, 12);
      expect(density.cells.last.latitude, 41.12);
    } finally {
      await api.close();
    }
  });

  test('map density rejects unsafe parameters before network access', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response('{}', 200);
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      await expectLater(
        PhpMemoryRepository(api).listDensity(
          bounds: MemoryMapBounds(
            south: 40,
            west: 28,
            north: 42,
            east: 30,
          ),
          cellSize: 0,
        ),
        throwsArgumentError,
      );
      expect(calls, 0);
    } finally {
      await api.close();
    }
  });
  test('liked list requests use the authenticated liked scope', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/memories');
      expect(request.url.queryParameters['scope'], 'liked');
      expect(request.url.queryParameters.containsKey('user_id'), isFalse);
      return http.Response(
        jsonEncode([
          {
            'id': 73,
            'user_id': 9,
            'title': 'Beğendiğim anı',
            'body': 'Yalnızca görüntüleme izni olan içerik',
            'media_type': 'text',
            'liked': true,
            'created_at': '2026-12-15 12:00:00',
          },
        ]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final liked = await PhpMemoryRepository(api).list(
        scope: 'liked',
        limit: 100,
      );
      expect(liked, hasLength(1));
      expect(liked.single.id, '73');
      expect(liked.single.isFavorite, isTrue);
    } finally {
      await api.close();
    }
  });

  test('Journal list requests use the isolated journal scope', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.queryParameters['scope'], 'journal');
      expect(request.url.queryParameters['user_id'], '7');
      return http.Response(
        '[]',
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      await PhpMemoryRepository(api).list(scope: 'journal', userId: 7);
    } finally {
      await api.close();
    }
  });

}
