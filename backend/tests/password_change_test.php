<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../core/auth.php';
require __DIR__ . '/../modules/identity/password_change.php';

function password_expect(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}

function password_expect_rejected(
  callable $operation,
  int $expectedStatus,
  string $message
): void {
  try {
    $operation();
  } catch (DomainException $error) {
    if ((int)$error->getCode() === $expectedStatus) return;
    throw new RuntimeException($message . ' (unexpected status ' . $error->getCode() . ')');
  }
  throw new RuntimeException($message . ' (request was accepted)');
}

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
ben_migrate($pdo);

$hash = password_hash('CurrentPass123', PASSWORD_DEFAULT);
$insertUser = $pdo->prepare(
  'INSERT INTO users(id,username,email,password_hash) VALUES(?,?,?,?)'
);
$insertUser->execute([1, 'owner', 'owner@example.test', $hash]);
$insertUser->execute([2, 'other', 'other@example.test', password_hash('OtherPass123', PASSWORD_DEFAULT)]);
$pdo->prepare(
  "INSERT INTO sessions(token,user_id,expires_at) VALUES
   ('current-session-token-00000000000000000000000000000000',1,datetime('now','+1 day')),
   ('other-session-token-00000000000000000000000000000000',1,datetime('now','+1 day')),
   ('unrelated-session-token-00000000000000000000000000000000',2,datetime('now','+1 day'))"
)->execute();

$currentToken = 'current-session-token-00000000000000000000000000000000';
password_expect_rejected(
  fn() => ben_change_account_password($pdo, 1, 'WrongPass123', 'NewSecurePass456', $currentToken),
  403,
  'An incorrect current password must be rejected'
);
password_expect_rejected(
  fn() => ben_change_account_password($pdo, 1, 'CurrentPass123', 'short', $currentToken),
  422,
  'A weak new password must be rejected'
);
password_expect_rejected(
  fn() => ben_change_account_password($pdo, 1, 'CurrentPass123', 'CurrentPass123', $currentToken),
  422,
  'Reusing the current password must be rejected'
);
password_expect_rejected(
  fn() => ben_change_account_password($pdo, 1, 'CurrentPass123', 'NewSecurePass456', 'expired-session-token-0000000000000000000000000000'),
  401,
  'An expired or foreign session must be rejected'
);

$result = ben_change_account_password(
  $pdo,
  1,
  'CurrentPass123',
  'NewSecurePass456',
  $currentToken
);
$stored = $pdo->prepare('SELECT password_hash FROM users WHERE id=1');
$stored->execute();
$newHash = (string)$stored->fetchColumn();
password_expect(($result['password_changed'] ?? false) === true, 'Password-change result must confirm success.');
password_expect(password_verify('NewSecurePass456', $newHash), 'The new password hash must verify.');
password_expect(!password_verify('CurrentPass123', $newHash), 'The old password must no longer verify.');
password_expect(
  (int)$pdo->query("SELECT COUNT(*) FROM sessions WHERE user_id=1")->fetchColumn() === 1,
  'Other sessions for the account must be revoked.'
);
password_expect(
  (int)$pdo->query("SELECT COUNT(*) FROM sessions WHERE token='" . ben_session_token_digest($currentToken) . "'")->fetchColumn() === 1,
  'The current session must remain active.'
);
password_expect(
  (int)$pdo->query("SELECT COUNT(*) FROM sessions WHERE user_id=2")->fetchColumn() === 1,
  'Unrelated user sessions must remain active.'
);

echo "Identity password change verifies the current password and revokes only other account sessions.\n";
