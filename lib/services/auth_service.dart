import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../core/errors/app_exception.dart';
import '../core/network/api_client.dart';
import '../core/network/auth_token_store.dart';
import '../features/identity/domain/ben_user.dart';
import '../features/identity/domain/identity_repository_contract.dart';

export '../features/identity/domain/ben_user.dart';

class AuthService implements IdentityRepositoryContract {
  static BenUser? currentUser;
  static const _userKey = 'ben_current_user';

  AuthService(this.api, {AuthTokenStore? tokenStore})
      : _tokenStore = tokenStore ?? AuthTokenStore();

  final ApiClient api;
  final AuthTokenStore _tokenStore;

  Future<bool> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_userKey);
    final token = await _tokenStore.read();
    if (token == null) return false;

    // Keep cached identity available if the server is temporarily unreachable.
    if (raw != null) {
      try {
        currentUser = BenUser.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map),
        );
      } catch (_) {
        currentUser = null;
        await prefs.remove(_userKey);
      }
    }

    await api.setToken(token);
    try {
      final remote = await api.get('auth/me');
      if (remote is! Map || remote['user'] is! Map) {
        return currentUser != null && currentUser!.id > 0;
      }
      currentUser = BenUser.fromJson(
        Map<String, dynamic>.from(remote['user'] as Map),
      );
      await _persistUser();
      return currentUser!.id > 0;
    } on UnauthorizedException {
      await clearSession();
      return false;
    } catch (_) {
      // Timeouts and server outages are not proof that the session expired.
      return currentUser != null && currentUser!.id > 0;
    }
  }

  Future<BenUser> register({
    required String username,
    required String email,
    required String password,
  }) async {
    final result = await api.post('auth/register', body: {
      'username': username,
      'email': email,
      'password': password,
    });
    return _acceptAuthResponse(result);
  }

  Future<BenUser> login({
    required String email,
    required String password,
  }) async {
    final result = await api.post('auth/login', body: {
      'email': email,
      'password': password,
    });
    return _acceptAuthResponse(result);
  }

  Future<BenUser> _acceptAuthResponse(dynamic result) async {
    if (result is! Map || result['user'] is! Map) {
      throw const ApiException('Sunucudan geçerli kullanıcı bilgisi alınamadı.');
    }
    final user = BenUser.fromJson(
      Map<String, dynamic>.from(result['user'] as Map),
    );
    final token = result['token']?.toString().trim();
    if (token == null || token.isEmpty) {
      throw const ApiException('Giriş yanıtında oturum anahtarı bulunamadı.');
    }
    await api.setToken(token);
    currentUser = user;
    await _persistUser();
    return user;
  }

  Future<void> logout() async {
    try {
      if (api.currentToken?.isNotEmpty == true) {
        await api.post('auth/logout');
      }
    } catch (_) {
      // Local logout must still complete when the network is unavailable.
    } finally {
      await clearSession();
    }
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    if (currentPassword.isEmpty) {
      throw const ApiException('Mevcut şifreni girmelisin.');
    }
    if (newPassword.length < 8 || newPassword.length > 72) {
      throw const ApiException('Yeni şifre 8-72 karakter arasında olmalı.');
    }
    if (currentPassword == newPassword) {
      throw const ApiException('Yeni şifren mevcut şifrenle aynı olamaz.');
    }
    await api.post(
      'account/password',
      body: {
        'current_password': currentPassword,
        'new_password': newPassword,
      },
    );
  }

  @override
  Future<void> requestPasswordRecovery({required String email}) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (!normalizedEmail.contains('@')) {
      throw const ApiException('Geçerli bir e-posta adresi gir.');
    }
    final result = await api.post(
      'auth/password/recovery/request',
      body: {'email': normalizedEmail},
    );
    if (result is! Map || result['accepted'] != true) {
      throw const ApiException('Şifre kurtarma isteği tamamlanamadı.');
    }
  }

  @override
  Future<void> completePasswordRecovery({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (!normalizedEmail.contains('@')) {
      throw const ApiException('Geçerli bir e-posta adresi gir.');
    }
    if (!RegExp(r'^\\d{8}
    final normalized = password;
    if (normalized.isEmpty) {
      throw const ApiException('Hesap silme için şifre gerekli.');
    }
    await api.post('account/delete', body: {'password': normalized});
    await clearSession();
  }

  Future<void> updateCachedUser(BenUser user) async {
    currentUser = user;
    await _persistUser();
  }

  Future<void> _persistUser() async {
    final user = currentUser;
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, jsonEncode(user.toJson()));
  }

  static Future<void> persistCurrentUser() async {
    final user = currentUser;
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, jsonEncode(user.toJson()));
  }

  Future<void> clearSession() async {
    currentUser = null;
    await api.setToken(null);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_userKey);
  }
}
).hasMatch(code.trim())) {
      throw const ApiException('E-postana gelen 8 haneli kodu gir.');
    }
    if (newPassword.length < 8 || newPassword.length > 72) {
      throw const ApiException('Yeni şifre 8-72 karakter arasında olmalı.');
    }
    final result = await api.post(
      'auth/password/recovery/complete',
      body: {
        'email': normalizedEmail,
        'code': code.trim(),
        'new_password': newPassword,
      },
    );
    if (result is! Map || result['password_reset'] != true) {
      throw const ApiException('Şifre yenileme tamamlanamadı.');
    }
  }

  @override
  Future<void> deleteAccount({required String password}) async {
    final normalized = password;
    if (normalized.isEmpty) {
      throw const ApiException('Hesap silme için şifre gerekli.');
    }
    await api.post('account/delete', body: {'password': normalized});
    await clearSession();
  }

  Future<void> updateCachedUser(BenUser user) async {
    currentUser = user;
    await _persistUser();
  }

  Future<void> _persistUser() async {
    final user = currentUser;
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, jsonEncode(user.toJson()));
  }

  static Future<void> persistCurrentUser() async {
    final user = currentUser;
    if (user == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_userKey, jsonEncode(user.toJson()));
  }

  Future<void> clearSession() async {
    currentUser = null;
    await api.setToken(null);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_userKey);
  }
}
