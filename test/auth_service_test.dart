import 'dart:convert';

import 'package:benapp/core/network/api_client.dart';
import 'package:benapp/core/network/auth_token_store.dart';
import 'package:benapp/services/auth_service.dart';
import 'package:benapp/features/identity/domain/identity_repository_contract.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryTokenStore extends AuthTokenStore {
  String? value;

  @override
  Future<String?> read() async => value;

  @override
  Future<void> write(String token) async {
    value = token;
  }

  @override
  Future<void> clear() async {
    value = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AuthService.currentUser = null;
    ApiClient.token = null;
  });

  Future<void> seedCachedUser() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'ben_current_user',
      jsonEncode({
        'id': 42,
        'username': 'ben_test',
        'email': 'ben@example.test',
        'xp': 0,
        'coins': 0,
      }),
    );
  }

  test('changePassword sends the confirmed account password update', () async {
    final requests = <http.Request>[];
    final tokenStore = _MemoryTokenStore()..value = 'active-token';
    final api = ApiClient(
      client: MockClient((request) async {
        requests.add(request);
        expect(request.method, 'POST');
        expect(request.url.path, '/api/account/password');
        expect(request.headers['authorization'], 'Bearer active-token');
        expect(
          jsonDecode(request.body),
          {
            'current_password': 'CurrentPass123',
            'new_password': 'NewSecurePass456',
          },
        );
        return http.Response(
          jsonEncode({'ok': true, 'password_changed': true}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      tokenStore: tokenStore,
      baseUrl: 'https://api.example.test/api',
    );
    final auth = AuthService(api, tokenStore: tokenStore);
    try {
      await auth.changePassword(
        currentPassword: 'CurrentPass123',
        newPassword: 'NewSecurePass456',
      );
      expect(requests, hasLength(1));
      expect(tokenStore.value, 'active-token');
    } finally {
      await api.close();
    }
  });

  test('changePassword rejects weak or unchanged passwords locally', () async {
    var requests = 0;
    final tokenStore = _MemoryTokenStore()..value = 'active-token';
    final api = ApiClient(
      client: MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      }),
      tokenStore: tokenStore,
      baseUrl: 'https://api.example.test/api',
    );
    final auth = AuthService(api, tokenStore: tokenStore);
    try {
      await expectLater(
        auth.changePassword(
          currentPassword: 'CurrentPass123',
          newPassword: 'short',
        ),
        throwsA(isA<ApiException>()),
      );
      await expectLater(
        auth.changePassword(
          currentPassword: 'same-password',
          newPassword: 'same-password',
        ),
        throwsA(isA<ApiException>()),
      );
      expect(requests, 0);
    } finally {
      await api.close();
    }
  });

  test('deleteAccount confirms the password and clears the local session', () async {
    final requests = <http.Request>[];
    final tokenStore = _MemoryTokenStore()..value = 'active-token';
    final api = ApiClient(
      client: MockClient((request) async {
        requests.add(request);
        expect(request.method, 'POST');
        expect(request.url.path, '/api/account/delete');
        expect(jsonDecode(request.body), {'password': 'correct-password'});
        return http.Response(
          jsonEncode({'ok': true}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
      tokenStore: tokenStore,
      baseUrl: 'https://api.example.test/api',
    );
    final auth = AuthService(api, tokenStore: tokenStore);
    AuthService.currentUser = const BenUser(
      id: 42,
      username: 'ben_test',
      email: 'ben@example.test',
    );
    try {
      await auth.deleteAccount(password: 'correct-password');
      expect(requests, hasLength(1));
      expect(AuthService.currentUser, isNull);
      expect(tokenStore.value, isNull);
      expect(
        (await SharedPreferences.getInstance()).containsKey('ben_current_user'),
        isFalse,
      );
    } finally {
      await api.close();
    }
  });

  test('deleteAccount rejects an empty password without making a request', () async {
    var requests = 0;
    final tokenStore = _MemoryTokenStore()..value = 'active-token';
    final api = ApiClient(
      client: MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      }),
      tokenStore: tokenStore,
      baseUrl: 'https://api.example.test/api',
    );
    try {
      await expectLater(
        AuthService(api, tokenStore: tokenStore).deleteAccount(password: ''),
        throwsA(isA<Exception>()),
      );
      expect(requests, 0);
      expect(tokenStore.value, 'active-token');
    } finally {
      await api.close();
    }
  });

  test('temporary server outage preserves the cached session', () async {
    await seedCachedUser();
    final tokenStore = _MemoryTokenStore()..value = 'test-token';
    final api = ApiClient(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'message': 'temporary outage'}),
          503,
        ),
      ),
      tokenStore: tokenStore,
      baseUrl: 'https://api.example.test/api',
    );
    final IdentityRepositoryContract auth = AuthService(api, tokenStore: tokenStore);

    expect(await auth.restoreSession(), isTrue);
    expect(AuthService.currentUser?.id, 42);
    expect(tokenStore.value, 'test-token');
    expect(
      (await SharedPreferences.getInstance()).containsKey('ben_current_user'),
      isTrue,
    );
  });

  test('a definitive 401 clears an expired session', () async {
    await seedCachedUser();
    final tokenStore = _MemoryTokenStore()..value = 'expired-token';
    final api = ApiClient(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'message': 'session expired'}),
          401,
        ),
      ),
      tokenStore: tokenStore,
      baseUrl: 'https://api.example.test/api',
    );
    final IdentityRepositoryContract auth = AuthService(api, tokenStore: tokenStore);

    expect(await auth.restoreSession(), isFalse);
    expect(AuthService.currentUser, isNull);
    expect(tokenStore.value, isNull);
    expect(
      (await SharedPreferences.getInstance()).containsKey('ben_current_user'),
      isFalse,
    );
  });
}
