import '../../media/domain/media_repository_contract.dart';

/// Trust, safety and privacy operations owned by the BEN Trust domain.
abstract interface class TrustRepositoryContract {
  Future<List<Map<String, dynamic>>> listBlockedUsers();

  Future<Map<String, dynamic>> getPrivacySettings();

  Future<void> updatePrivacySettings({required bool searchable});
  Future<bool> isCurrentUserAdmin();
  Future<void> blockUser(int userId);
  Future<void> unblockUser(int userId);
  Future<void> submitReport({
    required String targetType,
    required int targetId,
    required String reason,
    String details = '',
  });

  Future<List<Map<String, dynamic>>> listReports({String status = 'open'});

  Future<void> resolveReport({
    required int reportId,
    required String status,
  });

  Future<List<Map<String, dynamic>>> listMediaModeration({String status = 'review'});

  Future<void> resolveMediaModeration({
    required String filename,
    required String status,
  });

  ProtectedMediaRequest resolveMediaModerationPreview(String filename);

  Future<List<Map<String, dynamic>>> searchAdminUsers(String query);
}
