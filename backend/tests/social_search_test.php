<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/social/search.php';
require __DIR__ . '/../modules/trust/moderation.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$insert = $pdo->prepare('INSERT INTO users(username,email,password_hash) VALUES(?,?,?)');
$users = [];
foreach (['searcher', 'adams', 'adam_blocked', 'adrian_blocker', 'ada'] as $name) {
  $insert->execute([$name, $name . '@example.test', 'hash']);
  $users[$name] = (int)$pdo->lastInsertId();
}

$blocks = $pdo->prepare('INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(?,?)');
$blocks->execute([$users['searcher'], $users['adam_blocked']]);
$blocks->execute([$users['adrian_blocker'], $users['searcher']]);
if (!ben_trust_users_blocked($pdo, $users['searcher'], $users['adam_blocked']) ||
    !ben_trust_users_blocked($pdo, $users['searcher'], $users['adrian_blocker']) ||
    ben_trust_users_blocked($pdo, $users['searcher'], $users['adams'])) {
  throw new RuntimeException('Trust bilateral block policy returned an incorrect relationship result.');
}

$visible = ben_social_search_users($pdo, 'ad', $users['searcher']);
$visibleNames = array_column($visible, 'username');
sort($visibleNames);
if ($visibleNames !== ['ada', 'adams']) {
  throw new RuntimeException('Social search exposed the current user or a blocked relationship.');
}

$pdo->prepare(
  'INSERT INTO user_privacy_settings(user_id,searchable) VALUES(?,0)'
)->execute([$users['adams']]);

$privacyFiltered = ben_social_search_users($pdo, 'ad', $users['searcher']);
if (array_column($privacyFiltered, 'username') !== ['ada']) {
  throw new RuntimeException('Social search ignored the target account search-visibility preference.');
}

$anonymous = ben_social_search_users($pdo, 'ad', 0);
if (count($anonymous) !== 3) {
  throw new RuntimeException('Anonymous search exposed an account marked as not searchable.');
}

$shortQuery = ben_social_search_users($pdo, 'a', $users['searcher']);
if ($shortQuery !== []) {
  throw new RuntimeException('Social search accepted a query shorter than two characters.');
}

echo "Social user search respects bilateral blocks and short-query boundaries.\n";
