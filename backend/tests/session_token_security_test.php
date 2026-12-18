<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../core/auth.php';

function session_expect(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
ben_migrate($pdo);

$pdo->prepare(
  'INSERT INTO users(id,username,email,password_hash) VALUES(?,?,?,?)'
)->execute([1, 'owner', 'owner@example.test', password_hash('pass', PASSWORD_DEFAULT)]);

// Existing installs keep their current sessions and migrate them on first use.
$legacyToken = bin2hex(random_bytes(32));
$pdo->prepare(
  "INSERT INTO sessions(token,user_id,expires_at) VALUES(?,?,datetime('now','+1 day'))"
)->execute([$legacyToken, 1]);
session_expect(
  ben_session_user_id($pdo, $legacyToken) === 1,
  'A valid legacy session should remain usable during migration.'
);
$legacyStored = (string)$pdo->query('SELECT token FROM sessions')->fetchColumn();
session_expect(
  hash_equals(ben_session_token_digest($legacyToken), $legacyStored),
  'The legacy session token must be replaced by its SHA-256 digest.'
);
session_expect(
  !hash_equals($legacyToken, $legacyStored),
  'The original bearer token must not remain in the database.'
);

// A bounded deployment migration also upgrades sessions whose users have not
// returned since the new code was deployed.
$bulkLegacyTokens = [bin2hex(random_bytes(32)), bin2hex(random_bytes(32))];
$insertLegacy = $pdo->prepare(
  "INSERT INTO sessions(token,user_id,expires_at) VALUES(?,?,datetime('now','+1 day'))"
);
foreach ($bulkLegacyTokens as $legacy) $insertLegacy->execute([$legacy, 1]);
session_expect(
  ben_migrate_legacy_session_token_batch($pdo, 10) === 2,
  'The deployment migration should process all remaining legacy rows in its batch.'
);
foreach ($bulkLegacyTokens as $legacy) {
  $lookup = $pdo->prepare('SELECT 1 FROM sessions WHERE token=?');
  $lookup->execute([$legacy]);
  session_expect(!$lookup->fetchColumn(), 'A bulk-migrated plaintext token must not remain stored.');
  $lookup->execute([ben_session_token_digest($legacy)]);
  session_expect((bool)$lookup->fetchColumn(), 'The bulk-migrated digest must remain active.');
}

// Newly issued sessions return the bearer token only to the caller.
$newToken = ben_create_session($pdo, 1);
$newDigest = ben_session_token_digest($newToken);
$newStored = $pdo->prepare('SELECT token FROM sessions WHERE user_id=? AND token=?');
$newStored->execute([1, $newDigest]);
session_expect(
  $newStored->fetchColumn() === $newDigest,
  'New sessions must persist their digest rather than their bearer token.'
);
session_expect(
  ben_session_user_id($pdo, $newToken) === 1,
  'A newly issued digest-backed session should authenticate.'
);

// Expired and malformed credentials must not authenticate.
$pdo->prepare("UPDATE sessions SET expires_at=datetime('now','-1 minute') WHERE token=?")
  ->execute([$newDigest]);
session_expect(
  ben_session_user_id($pdo, $newToken) === 0,
  'An expired digest-backed session must be rejected.'
);
session_expect(
  ben_session_user_id($pdo, 'not-a-valid-token') === 0,
  'Malformed session tokens must be rejected.'
);

// Revoke supports legacy and digest-backed sessions during the rollout.
$legacyLogoutToken = bin2hex(random_bytes(32));
$pdo->prepare(
  "INSERT INTO sessions(token,user_id,expires_at) VALUES(?,?,datetime('now','+1 day'))"
)->execute([$legacyLogoutToken, 1]);
session_expect(
  ben_revoke_session($pdo, $legacyLogoutToken) === 1,
  'Logout must revoke an existing legacy plaintext session.'
);
session_expect(
  ben_revoke_session($pdo, $newToken) === 1,
  'Logout must revoke a digest-backed session.'
);

echo "Session tokens are stored as one-way digests and legacy sessions upgrade on use.\n";
