<?php
declare(strict_types=1);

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
  if (strlen($newPassword) < 8 || strlen($newPassword) > 72) {
    throw new DomainException('Yeni şifre 8-72 karakter arasında olmalı.', 422);
  }

  $activeSession = $pdo->prepare(
    'SELECT 1 FROM sessions
     WHERE token=? AND user_id=? AND expires_at>CURRENT_TIMESTAMP
     LIMIT 1'
  );
  $activeSession->execute([$currentSessionToken, $userId]);
  if (!$activeSession->fetchColumn()) {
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

    $revoke = $pdo->prepare('DELETE FROM sessions WHERE user_id=? AND token<>?');
    $revoke->execute([$userId, $currentSessionToken]);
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
