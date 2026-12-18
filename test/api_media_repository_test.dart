import 'dart:convert';
import 'dart:io';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/media/data/api_media_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('protected media requests use BEN origin and current auth headers', () async {
    final api = ApiClient(
      client: MockClient((_) async => http.Response('{}', 200)),
      baseUrl: 'https://api.example.test/api',
    );
    await api.setToken('media-test-token');
    try {
      final request = ApiMediaRepository(api).resolveProtectedMedia(
        'https://untrusted.example/old-prefix/media/photo_123.webp?download=1',
      );

      expect(
        request.uri,
        Uri.parse('https://api.example.test/api/media/photo_123.webp'),
      );
      expect(request.headers['Accept'], '*/*');
      expect(
        request.headers['Authorization'],
        'Bearer media-test-token',
      );
    } finally {
      await api.setToken(null);
      await api.close();
    }
  });

  test('avatar upload uses the authenticated media endpoint and field', () async {
    final directory = await Directory.systemTemp.createTemp('ben-avatar-test-');
    final file = File('${directory.path}/avatar.webp');
    await file.writeAsBytes([1, 2, 3, 4]);

    final api = ApiClient(
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/uploads/avatar');
        expect(request.headers['content-type'], startsWith('multipart/form-data'));
        expect(request.body, contains('name="avatar"'));
        expect(request.body, contains('filename="avatar.webp"'));
        return http.Response(
          '{"ok":true,"url":"/api/media/avatar.webp"}',
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );

    try {
      final url = await ApiMediaRepository(api).uploadAvatar(
        filePath: file.path,
      );
      expect(url, '/api/media/avatar.webp');
    } finally {
      await api.close();
      await directory.delete(recursive: true);
    }
  });

  test('memory media upload uses the shared protected media route', () async {
    final directory = await Directory.systemTemp.createTemp('ben-memory-media-');
    final file = File('${directory.path}/memory-photo.jpg');
    await file.writeAsBytes([8, 7, 6, 5]);

    final api = ApiClient(
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/uploads/media');
        expect(request.headers['content-type'], startsWith('multipart/form-data'));
        expect(request.headers['x-upload-id'], 'memory-local-123');
        expect(request.body, contains('name="media"'));
        expect(request.body, contains('filename="memory-photo.jpg"'));
        return http.Response(
          '{"ok":true,"url":"/api/media/memory-photo.jpg"}',
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      final url = await ApiMediaRepository(api).uploadMemoryMedia(
        filePath: file.path,
        idempotencyKey: 'memory-local-123',
      );
      expect(url, '/api/media/memory-photo.jpg');
    } finally {
      await api.close();
      await directory.delete(recursive: true);
    }
  });

  test('avatar upload rejects an empty or missing file before network', () async {
    var calls = 0;
    final api = ApiClient(
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
      baseUrl: 'https://api.example.test/api',
    );
    final repository = ApiMediaRepository(api);
    try {
      await expectLater(
        repository.uploadAvatar(filePath: '  '),
        throwsArgumentError,
      );
      await expectLater(
        repository.uploadAvatar(filePath: '/path/that/does/not/exist/avatar.png'),
        throwsA(isA<FileSystemException>()),
      );
      expect(calls, 0);
    } finally {
      await api.close();
    }
  });

  test('memory media upload rejects missing files and invalid retry keys before network', () async {
    final directory = await Directory.systemTemp.createTemp('ben-media-validation-');
    final file = File('${directory.path}/memory.jpg');
    await file.writeAsBytes([1, 2, 3]);
    var calls = 0;
    final api = ApiClient(
      client: MockClient((_) async {
        calls++;
        return http.Response('{"ok":true,"url":"/api/media/file.jpg"}', 200);
      }),
      baseUrl: 'https://api.example.test/api',
    );
    final repository = ApiMediaRepository(api);
    try {
      await expectLater(
        repository.uploadMemoryMedia(
          filePath: file.path,
          idempotencyKey: 'invalid retry key',
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.uploadMemoryMedia(
          filePath: '${directory.path}/missing.jpg',
          idempotencyKey: 'memory-retry-key-00001',
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(calls, 0);
    } finally {
      await api.close();
      await directory.delete(recursive: true);
    }
  });

  test('memory upload validates per-media size limits before network transfer', () async {
    final directory = await Directory.systemTemp.createTemp('ben-media-size-');
    final photo = File('${directory.path}/large-photo.jpg');
    final audio = File('${directory.path}/large-audio.mp3');
    final video = File('${directory.path}/large-video.mp4');
    for (final entry in [
      (file: photo, size: ApiMediaRepository.maxImageBytes + 1),
      (file: audio, size: ApiMediaRepository.maxAudioBytes + 1),
      (file: video, size: ApiMediaRepository.maxMemoryMediaBytes + 1),
    ]) {
      final handle = await entry.file.open(mode: FileMode.write);
      await handle.truncate(entry.size);
      await handle.close();
    }

    var calls = 0;
    final api = ApiClient(
      client: MockClient((_) async {
        calls++;
        return http.Response('{"ok":true,"url":"/api/media/unexpected"}', 200);
      }),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      for (final file in [photo, audio, video]) {
        await expectLater(
          ApiMediaRepository(api).uploadMemoryMedia(
            filePath: file.path,
            idempotencyKey: 'memory-size-check-0001',
          ),
          throwsA(isA<FileSystemException>()),
        );
      }
      expect(calls, 0);
    } finally {
      await api.close();
      await directory.delete(recursive: true);
    }
  });

  test('memory upload rejects an empty file before network transfer', () async {
    final directory = await Directory.systemTemp.createTemp('ben-media-empty-');
    final file = File('${directory.path}/empty.mp4');
    await file.writeAsBytes(const []);
    var calls = 0;
    final api = ApiClient(
      client: MockClient((_) async {
        calls++;
        return http.Response('{"ok":true,"url":"/api/media/unexpected"}', 200);
      }),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      await expectLater(
        ApiMediaRepository(api).uploadMemoryMedia(
          filePath: file.path,
          idempotencyKey: 'memory-empty-0001',
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(calls, 0);
    } finally {
      await api.close();
      await directory.delete(recursive: true);
    }
  });

  test('memory upload surfaces server idempotency conflicts without retrying as a new upload', () async {
    final directory = await Directory.systemTemp.createTemp('ben-media-conflict-');
    final file = File('${directory.path}/memory.jpg');
    await file.writeAsBytes([4, 5, 6]);
    var calls = 0;
    final api = ApiClient(
      client: MockClient((request) async {
        calls++;
        expect(request.headers['x-upload-id'], 'memory-retry-key-00002');
        return http.Response(
          jsonEncode({
            'ok': false,
            'message': 'Bu anı için farklı içerikte medya yüklenmiş.',
            'code': 'UPLOAD_ID_CONFLICT',
          }),
          409,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      await expectLater(
        ApiMediaRepository(api).uploadMemoryMedia(
          filePath: file.path,
          idempotencyKey: 'memory-retry-key-00002',
        ),
        throwsA(
          isA<ApiException>()
              .having((error) => error.statusCode, 'statusCode', 409)
              .having((error) => error.code, 'code', 'UPLOAD_ID_CONFLICT'),
        ),
      );
      expect(calls, 1);
    } finally {
      await api.close();
      await directory.delete(recursive: true);
    }
  });
}
