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
}
