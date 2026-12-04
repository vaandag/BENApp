import '../../../core/network/api_client.dart';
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
}
