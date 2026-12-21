import '../../../core/network/api_client.dart';
import '../../media/domain/media_repository_contract.dart';
import '../domain/trust_repository_contract.dart';

/// Existing BEN API adapter for Trust. Routes and payloads stay compatible.
final class ApiTrustRepository implements TrustRepositoryContract {
  const ApiTrustRepository(this._api);
  final ApiClient _api;

  @override
  Future<List<Map<String, dynamic>>> listBlockedUsers() async {
    final result = await _api.get('blocks');
    if (result is! List) return const <Map<String, dynamic>>[];
    return result.whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<Map<String, dynamic>> getPrivacySettings() async {
    final result = await _api.get('privacy/settings');
    if (result is! Map || result['searchable'] is! bool) {
      throw const FormatException('Gizlilik tercihleri geçersiz biçimde döndü.');
    }
    return Map<String, dynamic>.from(result);
  }

  @override
  Future<void> updatePrivacySettings({required bool searchable}) async {
    final result = await _api.post(
      'privacy/settings',
      body: {'searchable': searchable},
    );
    if (result is! Map || result['searchable'] != searchable) {
      throw const FormatException('Gizlilik tercihi sunucu tarafından doğrulanmadı.');
    }
  }

  @override
  Future<bool> isCurrentUserAdmin() async {
    try {
      final result = await _api.get('admin/status');
      return result is Map && result['is_admin'] == true;
    } catch (_) {
      // Failure must never grant elevated privileges.
      return false;
    }
  }

  @override
  Future<void> blockUser(int userId) async {
    if (userId <= 0) return;
    await _api.post('users/$userId/block');
  }

  @override
  Future<void> unblockUser(int userId) async {
    if (userId <= 0) return;
    await _api.delete('users/$userId/block');
  }

  @override
  Future<void> submitReport({
    required String targetType,
    required int targetId,
    required String reason,
    String details = '',
  }) async {
    if (targetId <= 0) return;
    await _api.post('reports', body: {
      'target_type': targetType,
      'target_id': targetId,
      'reason': reason,
      'details': details,
    });
  }

  @override
  Future<List<Map<String, dynamic>>> listReports({String status = 'open'}) async {
    const allowed = {'open', 'resolved', 'rejected'};
    if (!allowed.contains(status)) throw ArgumentError('Şikâyet durumu geçersiz.');
    final result = await _api.get('admin/reports', query: {'status': status});
    final rows = result is List ? result : const <dynamic>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<void> resolveReport({
    required int reportId,
    required String status,
  }) async {
    if (reportId <= 0 || !const {'resolved', 'rejected'}.contains(status)) {
      throw ArgumentError('Şikâyet güncelleme bilgileri geçersiz.');
    }
    await _api.post('admin/reports/$reportId/resolve', body: {'status': status});
  }

  @override
  Future<List<Map<String, dynamic>>> listMediaModeration({String status = 'review'}) async {
    const allowed = {'review', 'approved', 'rejected'};
    if (!allowed.contains(status)) {
      throw ArgumentError('Medya inceleme durumu geçersiz.');
    }
    final result = await _api.get('admin/media-moderation', query: {'status': status});
    final rows = result is List ? result : const <dynamic>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  @override
  Future<void> resolveMediaModeration({
    required String filename,
    required String status,
  }) async {
    if (!RegExp(r'^[A-Za-z0-9._-]{1,200}
    final normalized = query.trim();
    if (normalized.length < 2 || normalized.length > 40) return const [];
    final result = await _api.get('admin/users', query: {'q': normalized});
    final rows = result is List ? result : const <dynamic>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }
}
).hasMatch(filename) ||
        !const {'approved', 'rejected'}.contains(status)) {
      throw ArgumentError('Medya inceleme kararı geçersiz.');
    }
    await _api.post(
      'admin/media-moderation/${Uri.encodeComponent(filename)}/resolve',
      body: {'status': status},
    );
  }

  @override
  ProtectedMediaRequest resolveMediaModerationPreview(String filename) {
    if (!RegExp(r'^[A-Za-z0-9._-]{1,200}
    final normalized = query.trim();
    if (normalized.length < 2 || normalized.length > 40) return const [];
    final result = await _api.get('admin/users', query: {'q': normalized});
    final rows = result is List ? result : const <dynamic>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }
}
).hasMatch(filename)) {
      throw ArgumentError('Medya inceleme anahtarı geçersiz.');
    }
    return ProtectedMediaRequest(
      uri: _api.resolveEndpointUri(
        'admin/media-moderation/${Uri.encodeComponent(filename)}/preview',
      ),
      headers: Map<String, String>.unmodifiable(_api.authorizationHeaders),
    );
  }

  @override
  Future<List<Map<String, dynamic>>> searchAdminUsers(String query) async {
    final normalized = query.trim();
    if (normalized.length < 2 || normalized.length > 40) return const [];
    final result = await _api.get('admin/users', query: {'q': normalized});
    final rows = result is List ? result : const <dynamic>[];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }
}
