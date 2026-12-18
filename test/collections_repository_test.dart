import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/collections/data/api_collection_repository.dart';
import 'package:benapp/models/memory.dart';
import 'package:benapp/models/memory_collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('collection list parses server IDs, favorites and item counts', () async {
    final api = ApiClient(
      client: MockClient((request) async => http.Response(
            jsonEncode([
              {
                'id': 19,
                'name': 'İstanbul',
                'description': 'Şehir anıları',
                'is_favorite': 1,
                'item_count': 4,
                'legacy_id': 'old-collection',
                'created_at': '2026-12-18 10:00:00',
                'updated_at': '2026-12-18 11:00:00',
              }
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          )),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      final rows = await ApiCollectionRepository(api).list();
      expect(rows, hasLength(1));
      expect(rows.single.id, '19');
      expect(rows.single.isFavorite, isTrue);
      expect(rows.single.itemCount, 4);
      expect(rows.single.legacyId, 'old-collection');
    } finally {
      await api.close();
    }
  });

  test('legacy import sends only active-account memories and ignores journals', () async {
    Map<String, dynamic>? sent;
    final api = ApiClient(
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/collections/import');
        sent = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({'ok': true, 'collections_created': 1, 'memberships_added': 1}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );
    final now = DateTime.utc(2026, 12, 18);
    final collection = MemoryCollection(
      id: 'old-collection',
      name: 'Kıyı rotası',
      createdAt: now,
      updatedAt: now,
    );
    final memories = [
      Memory(
        id: 'local-owned-memory',
        ownerId: 7,
        type: MemoryType.text,
        collectionIds: const ['old-collection'],
        createdAt: now,
      ),
      Memory(
        id: 'other-account-memory',
        ownerId: 8,
        type: MemoryType.text,
        collectionIds: const ['old-collection'],
        createdAt: now,
      ),
      Memory(
        id: 'private-journal',
        ownerId: 7,
        type: MemoryType.text,
        entryFormat: 'journal',
        collectionIds: const ['old-collection'],
        createdAt: now,
      ),
    ];

    try {
      await ApiCollectionRepository(api).importLegacyCollections(
        userId: 7,
        collections: [collection],
        memories: memories,
      );
      final rows = sent!['collections'] as List;
      final payload = rows.single as Map<String, dynamic>;
      expect(payload['legacy_id'], 'old-collection');
      expect(payload['memory_ids'], ['local-owned-memory']);
    } finally {
      await api.close();
    }
  });
}
