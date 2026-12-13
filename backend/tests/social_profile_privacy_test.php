<?php
declare(strict_types=1);

$GLOBALS['ben_profile_test_viewer_id'] = 0;

function ben_optional_user_id(PDO $pdo): int {
  return max(0, (int)($GLOBALS['ben_profile_test_viewer_id'] ?? 0));
}

function ben_error(string $message, int $status = 400, string $code = 'ERROR'): never {
  throw new RuntimeException("$status $code: $message");
}

require __DIR__ . '/../core/schema.php';
require __DIR__ . '/../modules/trust/moderation.php';
require __DIR__ . '/../modules/social/routes.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$insert = $pdo->prepare(
  'INSERT INTO users(username,email,password_hash,xp,coins) VALUES(?,?,?,?,?)'
);
$insert->execute(['profile-viewer', 'viewer@example.test', 'hash', 15, 20]);
$viewerId = (int)$pdo->lastInsertId();
$insert->execute(['profile-owner', 'owner@example.test', 'hash', 480, 98765]);
$ownerId = (int)$pdo->lastInsertId();

function ben_test_fetch_profile(PDO $pdo, int $viewerId, int $targetId): array {
  $GLOBALS['ben_profile_test_viewer_id'] = $viewerId;
  ob_start();
  try {
    ben_dispatch_social_routes($pdo, 'users/' . $targetId, 'GET', [], []);
    $json = ob_get_clean();
  } catch (Throwable $error) {
    ob_end_clean();
    throw $error;
  }

  $profile = json_decode((string)$json, true);
  if (!is_array($profile)) {
    throw new RuntimeException('Public profile endpoint did not return a JSON object.');
  }
  return $profile;
}

$publicProfile = ben_test_fetch_profile($pdo, $viewerId, $ownerId);
if (array_key_exists('coins', $publicProfile) ||
    array_key_exists('email', $publicProfile) ||
    (int)($publicProfile['xp'] ?? -1) !== 480) {
  throw new RuntimeException('Public profile exposed private wallet/email data or lost public XP.');
}

$ownProfile = ben_test_fetch_profile($pdo, $ownerId, $ownerId);
if (array_key_exists('coins', $ownProfile) ||
    ($ownProfile['email'] ?? null) !== 'owner@example.test' ||
    (int)($ownProfile['xp'] ?? -1) !== 480) {
  throw new RuntimeException('Own profile leaked wallet balance or lost the authenticated email field.');
}

$anonymousProfile = ben_test_fetch_profile($pdo, 0, $ownerId);
if (array_key_exists('coins', $anonymousProfile) ||
    array_key_exists('email', $anonymousProfile)) {
  throw new RuntimeException('Anonymous profile response exposed private account fields.');
}

$authenticatedSearch = ben_social_search_users($pdo, 'profile-owner', $viewerId);
$anonymousSearch = ben_social_search_users($pdo, 'profile-owner', 0);
if (count($authenticatedSearch) !== 1 ||
    count($anonymousSearch) !== 1 ||
    array_key_exists('coins', $authenticatedSearch[0]) ||
    array_key_exists('coins', $anonymousSearch[0])) {
  throw new RuntimeException('User search exposed a private wallet balance.');
}

echo "Public profiles expose public XP but never wallet balances; email remains owner-only.\\n";
