import 'ben_user.dart';

/// Identity operations consumed by application and presentation layers.
abstract interface class IdentityRepositoryContract {
  Future<bool> restoreSession();

  Future<BenUser> register({
    required String username,
    required String email,
    required String password,
  });

  Future<BenUser> login({
    required String email,
    required String password,
  });

  Future<void> logout();

  Future<void> deleteAccount({required String password});

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  });

  Future<void> requestPasswordRecovery({required String email});

  Future<void> completePasswordRecovery({
    required String email,
    required String code,
    required String newPassword,
  });

  Future<void> updateCachedUser(BenUser user);
}
