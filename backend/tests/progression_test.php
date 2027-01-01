<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/progression/service.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$user = $pdo->prepare('INSERT INTO users(username,email,password_hash) VALUES(?,?,?)');
$user->execute(['progress-user','progress@example.test','hash']);
$targetUserId = (int)$pdo->lastInsertId();
$user->execute(['other-user','other@example.test','hash']);
$emptyUserId = (int)$pdo->lastInsertId();

$memory = $pdo->prepare(
  'INSERT INTO memories(user_id,title,post_type,lat,lng,created_at) VALUES(?,?,?,?,?,?)'
);
$memory->execute([$targetUserId,'Memory one','memory',40.7128,-74.0060,'2021-05-12 10:00:00']);
$memory->execute([$targetUserId,'Memory two','memory',35.6762,139.6503,'2024-08-18 14:30:00']);
$memory->execute([$targetUserId,'Story one','story',41.0082,28.9784,'2025-03-01 09:00:00']);

$comment = $pdo->prepare('INSERT INTO comments(memory_id,user_id,body) VALUES(?,?,?)');
for ($i = 0; $i < 3; $i++) {
  $comment->execute([1,$targetUserId,'Comment ' . $i]);
}

$like = $pdo->prepare('INSERT INTO memory_likes(memory_id,user_id) VALUES(?,?)');
for ($i = 1; $i <= 4; $i++) {
  $like->execute([$i,$targetUserId]);
}

$follow = $pdo->prepare('INSERT INTO follows(follower_id,following_id) VALUES(?,?)');
for ($i = 2; $i <= 6; $i++) {
  $follow->execute([$targetUserId,$i]);
}

$room = $pdo->prepare("INSERT INTO regional_rooms(slug,name,country) VALUES('tr-test','Test','TR')");
$room->execute();
$regional = $pdo->prepare('INSERT INTO regional_messages(room_id,user_id,body) VALUES(1,?,?)');
for ($i = 0; $i < 6; $i++) {
  $regional->execute([$targetUserId,'Regional ' . $i]);
}

$live = $pdo->prepare("INSERT INTO lives(user_id,title,status) VALUES(?,?,'ended')");
for ($i = 0; $i < 2; $i++) {
  $live->execute([$targetUserId,'Live ' . $i]);
}

$liveChat = $pdo->prepare('INSERT INTO live_chat_messages(live_id,user_id,body) VALUES(1,?,?)');
for ($i = 0; $i < 10; $i++) {
  $liveChat->execute([$targetUserId,'Chat ' . $i]);
}

$summary = ben_progression_summary($pdo, $targetUserId);
$counts = $summary['counts'];
$expectedCounts = [
  'memories' => 2,
  'stories' => 1,
  'memory_years' => 2,
  'memory_places' => 2,
  'comments' => 3,
  'likes' => 4,
  'following' => 5,
  'regional_messages' => 6,
  'discovery_task_xp' => 0,
  'regions_explored' => 0,
  'places_saved' => 0,
  'public_collections' => 0,
];
if ($counts !== $expectedCounts) {
  throw new RuntimeException('Progression activity counters do not match canonical domain tables.');
}

$expectedXp = 403;
if ($summary['xp'] !== $expectedXp ||
    $summary['level'] !== 2 ||
    $summary['base_xp'] !== 500 ||
    $summary['next_xp'] !== 1000 ||
    abs($summary['progress'] - 0.066) > 0.000001) {
  throw new RuntimeException('Progression XP, level or progress calculation is incorrect.');
}

$badges = [];
foreach ($summary['badges'] as $badge) $badges[$badge['id']] = $badge;
if (count($badges) !== 12 ||
    $summary['total_badges'] !== 13 ||
    $badges['first_memory']['earned'] !== true ||
    $badges['first_story']['earned'] !== true ||
    $badges['first_comment']['earned'] !== true ||
    $badges['local_voice']['earned'] !== false ||
    $badges['time_keeper']['earned'] !== false ||
    $badges['time_keeper']['current'] !== 2 ||
    abs($badges['time_keeper']['progress'] - (2 / 3)) > 0.000001 ||
    $badges['world_mapper']['earned'] !== false ||
    $badges['world_mapper']['current'] !== 2 ||
    abs($badges['world_mapper']['progress'] - 0.4) > 0.000001 ||
    $badges['first_region']['earned'] !== false ||
    $badges['place_collector']['earned'] !== false ||
    $badges['public_curator']['earned'] !== false ||
    $summary['earned_badges'] !== 3) {
  throw new RuntimeException('Progression badge unlock rules or totals are incorrect.');
}

$empty = ben_progression_summary($pdo, $emptyUserId);
if ($empty['xp'] !== 0 || $empty['level'] !== 1 ||
    $empty['progress'] !== 0 || $empty['earned_badges'] !== 0) {
  throw new RuntimeException('New account progression defaults are incorrect.');
}

$invalidRejected = false;
try {
  ben_progression_summary($pdo, 0);
} catch (InvalidArgumentException) {
  $invalidRejected = true;
}
if (!$invalidRejected) {
  throw new RuntimeException('Progression accepted a non-positive user ID.');
}

echo "Progression XP, level, activity counters and badge rules are consistent.\n";
