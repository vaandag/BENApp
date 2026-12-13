<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/identity/password_recovery.php';

function recovery_expect(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}
function recovery_expect_rejected(callable $operation, int $status, string $message): void {
  try {
    $operation();
  } catch (DomainException $error) {
    if ((int)$error->getCode() === $status) return;
    throw new RuntimeException($message . ' (unexpected status ' . $error->getCode() . ')');
  }
  throw new RuntimeException($message . ' (request was accepted)');
}

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
ben_migrate($pdo);

$insert = $pdo->prepare('INSERT INTO users(id,username,email,password_hash) VALUES(?,?,?,?)');
$insert->execute([1, 'bican', 'bican@example.test', password_hash('OldPassword123', PASSWORD_DEFAULT)]);
$insert->execute([2, 'other', 'other@example.test', password_hash('OtherPassword123', PASSWORD_DEFAULT)]);
$pdo->prepare(
  "INSERT INTO sessions(token,user_id,expires_at) VALUES
   ('owner-session-token-00000000000000000000000000000000',1,datetime('now','+1 day')),
   ('owner-second-session-token-0000000000000000000000000000',1,datetime('now','+1 day')),
   ('other-session-token-00000000000000000000000000000000',2,datetime('now','+1 day'))"
)->execute();

$deliveredCode = null;
$sentTo = null;
ben_request_password_recovery(
  $pdo,
  'BICAN@example.test',
  function (string $email, string $code, string $username) use (&$deliveredCode, &$sentTo): void {
    $sentTo = $email;
    $deliveredCode = $code;
    recovery_expect($username === 'bican', 'Recovery mailer must receive account username.');
  }
);
recovery_expect($sentTo === 'bican@example.test', 'Recovery email must be normalized.');
recovery_expect(is_string($deliveredCode) && preg_match('/^\d{8}$/D', $deliveredCode) === 1, 'Mailer must receive an eight-digit code.');
$storedHash = (string)$pdo->query('SELECT code_hash FROM password_recovery_codes WHERE user_id=1')->fetchColumn();
recovery_expect($storedHash !== $deliveredCode && password_verify((string)$deliveredCode, $storedHash), 'Only a code hash may be stored.');
recovery_expect(ben_request_password_recovery($pdo, 'missing@example.test', fn() => null)['accepted'] === true, 'Unknown addresses must receive the same accepted response.');

recovery_expect_rejected(
  fn() => ben_complete_password_recovery($pdo, 'bican@example.test', '00000000', 'NewPassword456'),
  422,
  'An incorrect code must be rejected'
);
$attempts = (int)$pdo->query('SELECT attempts FROM password_recovery_codes WHERE user_id=1')->fetchColumn();
recovery_expect($attempts === 1, 'Incorrect codes must increment the attempt counter.');

$result = ben_complete_password_recovery($pdo, 'bican@example.test', (string)$deliveredCode, 'NewPassword456');
$newHash = (string)$pdo->query('SELECT password_hash FROM users WHERE id=1')->fetchColumn();
recovery_expect(($result['password_reset'] ?? false) === true, 'Successful recovery must report completion.');
recovery_expect(password_verify('NewPassword456', $newHash), 'Replacement password must verify.');
recovery_expect(!password_verify('OldPassword123', $newHash), 'Old password must no longer verify.');
recovery_expect((int)$pdo->query('SELECT COUNT(*) FROM sessions WHERE user_id=1')->fetchColumn() === 0, 'All recovered-account sessions must be revoked.');
recovery_expect((int)$pdo->query('SELECT COUNT(*) FROM password_recovery_codes WHERE user_id=1')->fetchColumn() === 0, 'Successful recovery must consume the code.');
recovery_expect((int)$pdo->query('SELECT COUNT(*) FROM sessions WHERE user_id=2')->fetchColumn() === 1, 'Unrelated sessions must remain untouched.');
recovery_expect_rejected(
  fn() => ben_complete_password_recovery($pdo, 'bican@example.test', (string)$deliveredCode, 'AnotherPassword789'),
  422,
  'A consumed recovery code must not be reusable'
);

$failedPdo = new PDO('sqlite::memory:');
$failedPdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$failedPdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
ben_migrate($failedPdo);
$failedPdo->prepare('INSERT INTO users(id,username,email,password_hash) VALUES(1,?,?,?)')
  ->execute(['mailfail', 'mailfail@example.test', password_hash('SomePassword123', PASSWORD_DEFAULT)]);
recovery_expect_rejected(
  fn() => ben_request_password_recovery($failedPdo, 'mailfail@example.test', function (): void {
    throw new RuntimeException('simulated mail outage');
  }),
  503,
  'A mail failure must not claim that a code was sent'
);
recovery_expect((int)$failedPdo->query('SELECT COUNT(*) FROM password_recovery_codes')->fetchColumn() === 0, 'Failed delivery must remove the unsent code.');

echo "Identity password recovery stores one-time code hashes, limits attempts, revokes sessions and avoids account enumeration.\n";
