<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/identity/password_recovery.php';
require __DIR__ . '/../modules/identity/account_deletion.php';
require __DIR__ . '/../modules/identity/account_deletion_requests.php';

function deletion_request_expect(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}
function deletion_request_rejected(callable $operation, int $status, string $message): void {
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

$insert = $pdo->prepare(
  'INSERT INTO users(id,username,email,password_hash) VALUES(?,?,?,?)'
);
$insert->execute([1, 'delete-me', 'delete-me@example.test', password_hash('Password123', PASSWORD_DEFAULT)]);
$insert->execute([2, 'keep-me', 'keep-me@example.test', password_hash('Password456', PASSWORD_DEFAULT)]);
$pdo->exec(
  "INSERT INTO sessions(token,user_id,expires_at) VALUES
   ('delete-session',1,datetime('now','+1 day')),
   ('keep-session',2,datetime('now','+1 day'))"
);

$root = sys_get_temp_dir() . '/ben_external_delete_' . bin2hex(random_bytes(5));
$avatars = $root . '/avatars';
$media = $root . '/media';
mkdir($avatars, 0775, true);
mkdir($media, 0775, true);
file_put_contents($avatars . '/u_1_avatar.jpg', 'delete');
file_put_contents($avatars . '/u_2_avatar.jpg', 'keep');
file_put_contents($media . '/u_1_memory.jpg', 'delete');
file_put_contents($media . '/u_2_memory.jpg', 'keep');

try {
  $sentCode = null;
  $sentEmail = null;
  $sentUsername = null;
  $accepted = ben_request_external_account_deletion(
    $pdo,
    ' DELETE-ME@EXAMPLE.TEST ',
    function (string $email, string $code, string $username) use (&$sentCode, &$sentEmail, &$sentUsername): void {
      $sentEmail = $email;
      $sentCode = $code;
      $sentUsername = $username;
    }
  );

  deletion_request_expect(($accepted['accepted'] ?? false) === true, 'A known address should receive a generic accepted response.');
  deletion_request_expect($sentEmail === 'delete-me@example.test', 'The email address should be normalized before delivery.');
  deletion_request_expect($sentUsername === 'delete-me', 'The mailer should receive the account username.');
  deletion_request_expect(is_string($sentCode) && preg_match('/^\d{8}$/D', $sentCode) === 1, 'The mailer should receive an eight-digit code.');

  $storedHash = (string)$pdo->query('SELECT code_hash FROM account_deletion_codes WHERE user_id=1')->fetchColumn();
  deletion_request_expect($storedHash !== $sentCode && password_verify((string)$sentCode, $storedHash), 'Only a hash of the code should be stored.');

  $unknown = ben_request_external_account_deletion(
    $pdo,
    'missing@example.test',
    fn() => throw new RuntimeException('Unknown email must not trigger mail.')
  );
  deletion_request_expect(($unknown['accepted'] ?? false) === true, 'Unknown email addresses must receive the same generic response.');

  $wrongCode = $sentCode === '00000000' ? '11111111' : '00000000';
  deletion_request_rejected(
    fn() => ben_complete_external_account_deletion($pdo, 'delete-me@example.test', $wrongCode, $avatars, $media),
    422,
    'An incorrect deletion code must be rejected.'
  );
  $attempts = (int)$pdo->query('SELECT attempts FROM account_deletion_codes WHERE user_id=1')->fetchColumn();
  deletion_request_expect($attempts === 1, 'Incorrect deletion codes must increment attempts.');

  $result = ben_complete_external_account_deletion(
    $pdo,
    'delete-me@example.test',
    (string)$sentCode,
    $avatars,
    $media
  );
  deletion_request_expect(($result['deleted'] ?? false) === true, 'A valid email code should complete account deletion.');
  deletion_request_expect((int)$pdo->query('SELECT COUNT(*) FROM users WHERE id=1')->fetchColumn() === 0, 'The confirmed account should be deleted.');
  deletion_request_expect((int)$pdo->query('SELECT COUNT(*) FROM users WHERE id=2')->fetchColumn() === 1, 'An unrelated account must remain.');
  deletion_request_expect((int)$pdo->query('SELECT COUNT(*) FROM sessions WHERE user_id=1')->fetchColumn() === 0, 'The deleted account sessions must be removed.');
  deletion_request_expect((int)$pdo->query('SELECT COUNT(*) FROM account_deletion_codes WHERE user_id=1')->fetchColumn() === 0, 'The consumed deletion code must not remain.');
  deletion_request_expect(!is_file($avatars . '/u_1_avatar.jpg'), 'The deleted account avatar must be removed.');
  deletion_request_expect(!is_file($media . '/u_1_memory.jpg'), 'The deleted account media must be removed.');
  deletion_request_expect(is_file($avatars . '/u_2_avatar.jpg'), 'An unrelated account avatar must remain.');
  deletion_request_expect(is_file($media . '/u_2_memory.jpg'), 'An unrelated account media file must remain.');

  $lockedCode = null;
  ben_request_external_account_deletion(
    $pdo,
    'keep-me@example.test',
    function (string $email, string $code) use (&$lockedCode): void {
      $lockedCode = $code;
    }
  );
  for ($attempt = 0; $attempt < 5; $attempt++) {
    deletion_request_rejected(
      fn() => ben_complete_external_account_deletion(
        $pdo,
        'keep-me@example.test',
        $lockedCode === '99999999' ? '00000000' : '99999999',
        $avatars,
        $media
      ),
      422,
      'Invalid codes must remain rejected.'
    );
  }
  deletion_request_rejected(
    fn() => ben_complete_external_account_deletion($pdo, 'keep-me@example.test', (string)$lockedCode, $avatars, $media),
    422,
    'A code must be locked after five failed attempts.'
  );
  deletion_request_expect((int)$pdo->query('SELECT COUNT(*) FROM users WHERE id=2')->fetchColumn() === 1, 'The locked account must not be deleted.');

  $pdo->exec("UPDATE account_deletion_codes SET expires_at=datetime('now','-1 minute') WHERE user_id=2");
  deletion_request_rejected(
    fn() => ben_complete_external_account_deletion($pdo, 'keep-me@example.test', (string)$lockedCode, $avatars, $media),
    422,
    'An expired code must not be accepted.'
  );

  deletion_request_rejected(
    fn() => ben_request_external_account_deletion(
      $pdo,
      'keep-me@example.test',
      function (): void { throw new RuntimeException('simulated email outage'); }
    ),
    503,
    'A failed email delivery must not claim that a code was sent.'
  );
  deletion_request_expect((int)$pdo->query('SELECT COUNT(*) FROM account_deletion_codes WHERE user_id=2')->fetchColumn() === 0, 'An undelivered code must be removed.');
} finally {
  foreach ([$avatars, $media, $root] as $directory) {
    foreach (glob($directory . '/*') ?: [] as $file) {
      if (is_file($file)) @unlink($file);
    }
    if (is_dir($directory)) @rmdir($directory);
  }
}

echo "External account deletion verifies email ownership, consumes one-time codes and removes only the confirmed account.\n";
