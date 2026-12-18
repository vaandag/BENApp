<?php
declare(strict_types=1);

require_once __DIR__ . '/../../core/auth.php';

/**
 * Change an account password after verifying both the current password and
 * the still-active bearer session. Other sessions are revoked atomically.
 */
function ben_change_account_password(
  PDO $pdo,
  int $userId,
  string $currentPassword,
  string $newPassword,
  string $currentSessionToken
): array {
  if ($userId <= 0 || trim($currentSessionToken) === '') {
    throw new DomainException('Geçerli oturum gerekli.', 401);
  }
  if ($currentPassword === '') {
    throw new DomainException('Mevcut şifreni girmelisin.', 422);
  }
  if (!ben_password_meets_policy($newPassword)) {
    throw new DomainException('Yeni şifre en az 8 karakter olmalı ve 72 baytı geçmemeli.', 422);
  }

  if (ben_session_user_id($pdo, $currentSessionToken) !== $userId) {
    throw new DomainException('Oturum süresi dolmuş. Yeniden giriş yap.', 401);
  }

  $user = $pdo->prepare('SELECT password_hash FROM users WHERE id=? LIMIT 1');
  $user->execute([$userId]);
  $currentHash = $user->fetchColumn();
  if (!is_string($currentHash) || $currentHash === '') {
    throw new DomainException('Kullanıcı bulunamadı.', 404);
  }
  if (!password_verify($currentPassword, $currentHash)) {
    throw new DomainException('Mevcut şifren doğru değil.', 403);
  }
  if (password_verify($newPassword, $currentHash)) {
    throw new DomainException('Yeni şifren mevcut şifrenle aynı olamaz.', 422);
  }

  $newHash = password_hash($newPassword, PASSWORD_DEFAULT);
  if (!is_string($newHash) || $newHash === '') {
    throw new RuntimeException('Yeni şifre güvenli biçimde oluşturulamadı.');
  }

  $pdo->beginTransaction();
  try {
    $update = $pdo->prepare(
      'UPDATE users SET password_hash=? WHERE id=? AND password_hash=?'
    );
    $update->execute([$newHash, $userId, $currentHash]);
    if ($update->rowCount() !== 1) {
      throw new DomainException('Şifre aynı anda başka bir oturumda değiştirilmiş.', 409);
    }

    $currentDigest = ben_session_token_digest($currentSessionToken);
    $revoke = $pdo->prepare('DELETE FROM sessions WHERE user_id=? AND token<>?');
    $revoke->execute([$userId, $currentDigest]);
    $revokedSessions = $revoke->rowCount();

    $pdo->commit();
    return [
      'password_changed' => true,
      'other_sessions_revoked' => $revokedSessions,
    ];
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}
