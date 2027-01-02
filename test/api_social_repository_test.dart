import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/features/social/data/api_social_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('searchUsers maps the existing users endpoint', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/users');
      expect(request.url.queryParameters['q'], 'deniz');
      return http.Response(
        jsonEncode([
          {'id': 8, 'username': 'deniz'},
          {'id': 9, 'username': 'deniz2'},
        ]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final users = await ApiSocialRepository(api).searchUsers('deniz');
      expect(users, hasLength(2));
      expect(users.first['username'], 'deniz');
    } finally {
      await api.close();
    }
  });

  test('getUser keeps viewer_id query compatibility', () async {
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/users/12');
      expect(request.url.queryParameters['viewer_id'], '4');
      return http.Response(
        jsonEncode({'id': 12, 'username': 'ada', 'followers': 3}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final user = await ApiSocialRepository(api).getUser(12, viewerId: 4);
      expect(user['username'], 'ada');
      expect(user['followers'], 3);
    } finally {
      await api.close();
    }
  });

  test('listFollowers and listFollowing use the existing backend routes', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response(
        jsonEncode([{'id': 12, 'username': 'ada', 'avatar_url': '/avatar.jpg'}]),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiSocialRepository(api);
      final followers = await repository.listFollowers(4);
      final following = await repository.listFollowing(4);
      expect(followers.single['username'], 'ada');
      expect(following.single['id'], 12);
      expect(requests.map((request) => request.url.path).toList(), [
        '/api/users/followers',
        '/api/users/following',
      ]);
      expect(
        requests.every((request) => request.url.queryParameters['user_id'] == '4'),
        isTrue,
      );
    } finally {
      await api.close();
    }
  });

  test('relationship lists reject invalid user IDs', () async {
    final api = ApiClient(
      client: MockClient((_) async => http.Response('[]', 200)),
      baseUrl: 'https://api.example.test/api',
    );
    try {
      await expectLater(ApiSocialRepository(api).listFollowers(0), throwsArgumentError);
      await expectLater(ApiSocialRepository(api).listFollowing(-1), throwsArgumentError);
    } finally {
      await api.close();
    }
  });

  test('followUser preserves the existing follow payload', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/follow');
      final payload = jsonDecode(request.body) as Map<String, dynamic>;
      expect(payload['follower_id'], 4);
      expect(payload['following_id'], 12);
      return http.Response(
        jsonEncode({'active': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final response = await ApiSocialRepository(api).followUser(
        followerId: 4,
        followingId: 12,
      );
      expect(response['active'], isTrue);
    } finally {
      await api.close();
    }
  });
  test('updateOwnProfile preserves profile fields and returns the saved user', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/users/profile');
      expect(jsonDecode(request.body), {
        'username': 'ben_user',
        'bio': 'Yeni bio',
        'avatar_url': '/api/media/avatar.webp',
        'bio_font': 'default',
        'bio_color': 123456,
      });
      return http.Response(
        jsonEncode({
          'ok': true,
          'user': {'id': 4, 'username': 'ben_user', 'avatar_url': '/api/media/avatar.webp'},
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final user = await ApiSocialRepository(api).updateOwnProfile(
        username: ' ben_user ',
        bio: 'Yeni bio',
        avatarUrl: '/api/media/avatar.webp',
        bioFont: 'default',
        bioColor: 123456,
      );
      expect(user['username'], 'ben_user');
      expect(user['id'], 4);
    } finally {
      await api.close();
    }
  });

  test('comment operations preserve existing routes and payloads', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add('${request.method} ${request.url.path}');
      if (request.url.path == '/api/memories/22/comments') {
        return http.Response(
          jsonEncode([{'id': 7, 'memory_id': 22, 'body': 'Merhaba'}]),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/comments' && request.method == 'POST') {
        expect(jsonDecode(request.body), {
          'memory_id': 22,
          'body': 'Yanıt',
          'parent_comment_id': 7,
        });
        return http.Response(
          jsonEncode({'ok': true, 'id': 8, 'parent_comment_id': 7}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      if (request.url.path == '/api/comments/8/like') {
        return http.Response(
          jsonEncode({'ok': true, 'active': true, 'count': 3}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }
      return http.Response(
        jsonEncode({'ok': true}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final api = ApiClient(client: client, baseUrl: 'https://api.example.test/api');
    try {
      final repository = ApiSocialRepository(api);
      final comments = await repository.listMemoryComments(22);
      expect(comments.single['id'], 7);
      final id = await repository.createComment(
        memoryId: 22,
        body: ' Yanıt ',
        parentCommentId: 7,
      );
      expect(id, 8);
      await repository.editComment(commentId: 8, body: 'Düzenlendi');
      final liked = await repository.toggleCommentLike(8);
      expect(liked['active'], isTrue);
      await repository.deleteComment(8);
      expect(calls, [
        'GET /api/memories/22/comments',
        'POST /api/comments',
        'POST /api/comments/8/edit',
        'POST /api/comments/8/like',
        'DELETE /api/comments/8',
      ]);
    } finally {
      await api.close();
    }
  });
}
