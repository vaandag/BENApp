<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/memories/routes.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$insertUser = $pdo->prepare(
  'INSERT INTO users(username,email,password_hash) VALUES(?,?,?)'
);
$users = [];
foreach (['viewer', 'followed', 'blocked', 'stranger'] as $name) {
  $insertUser->execute([$name, $name . '@example.test', 'hash']);
  $users[$name] = (int)$pdo->lastInsertId();
}

$pdo->prepare('INSERT INTO follows(follower_id,following_id) VALUES(?,?)')
  ->execute([$users['viewer'], $users['followed']]);
$pdo->prepare('INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(?,?)')
  ->execute([$users['viewer'], $users['blocked']]);

$insertMemory = $pdo->prepare(
  'INSERT INTO memories(user_id,title,body,lat,lng,media_type,privacy,post_type,expires_at)
   VALUES(?,?,?,?,?,?,?,?,?)'
);
$add = static function (
  string $owner,
  string $title,
  ?float $lat,
  ?float $lng,
  string $privacy = 'public',
  string $postType = 'memory',
  ?string $expiresAt = null,
  string $mediaType = 'text'
) use ($pdo, $insertMemory, $users): int {
  $insertMemory->execute([
    $users[$owner],
    $title,
    '',
    $lat,
    $lng,
    $mediaType,
    $privacy,
    $postType,
    $expiresAt,
  ]);
  return (int)$pdo->lastInsertId();
};

$publicId = $add('stranger', 'Public viewport', 41.01, 29.01);
$followedId = $add('followed', 'Follower viewport', 41.02, 29.02, 'followers');
$ownPrivateId = $add('viewer', 'Own private viewport', 41.03, 29.03, 'private');
$activeStoryId = $add('stranger', 'Active story', 41.04, 29.04, 'public', 'story',
  gmdate('Y-m-d H:i:s', time() + 3600));
$add('stranger', 'Outside viewport', 43.0, 29.0);
$add('blocked', 'Blocked author', 41.05, 29.05);
$add('stranger', 'Follower-only stranger', 41.06, 29.06, 'followers');
$add('stranger', 'Private stranger', 41.07, 29.07, 'private');
$add('stranger', 'Expired story', 41.08, 29.08, 'public', 'story',
  gmdate('Y-m-d H:i:s', time() - 3600));
$add('stranger', 'Unlocated', null, null);

$bounds = [
  'south' => 40.0,
  'west' => 28.0,
  'north' => 42.0,
  'east' => 30.0,
  'limit' => 100,
];
$page = ben_memory_map_discover($pdo, $users['viewer'], $bounds);
$ids = array_map(static fn(array $row): int => (int)$row['id'], $page['items']);
$expected = [$publicId, $followedId, $ownPrivateId, $activeStoryId];
sort($ids);
sort($expected);
if ($ids !== $expected || $page['total_count'] !== 4 || $page['has_more'] !== false) {
  throw new RuntimeException('Viewport discovery exposed unauthorized memories or missed permitted memories.');
}

$stories = ben_memory_map_discover(
  $pdo,
  $users['viewer'],
  $bounds + ['post_type' => 'story']
);
if ($stories['total_count'] !== 1 ||
    (int)$stories['items'][0]['id'] !== $activeStoryId) {
  throw new RuntimeException('Story-only viewport discovery did not respect expiry and type filtering.');
}

$smallPage = ben_memory_map_discover(
  $pdo,
  $users['viewer'],
  array_merge($bounds, ['limit' => 2])
);
if (count($smallPage['items']) !== 2 ||
    $smallPage['total_count'] !== 4 ||
    $smallPage['has_more'] !== true ||
    $smallPage['next_cursor'] <= 0) {
  throw new RuntimeException('Viewport cursor page or independent total count is incorrect.');
}
$nextPage = ben_memory_map_discover(
  $pdo,
  $users['viewer'],
  array_merge($bounds, ['limit' => 2, 'before_id' => $smallPage['next_cursor']])
);
$combined = array_merge(
  array_column($smallPage['items'], 'id'),
  array_column($nextPage['items'], 'id')
);
if (count(array_unique($combined)) !== 4 ||
    $nextPage['has_more'] !== false ||
    $nextPage['total_count'] !== 4) {
  throw new RuntimeException('Viewport pagination duplicated or skipped visible memory records.');
}

$photoId = $add('stranger', 'Photo viewport', 41.09, 29.09, 'public', 'memory', null, 'photo');
$photos = ben_memory_map_discover($pdo, $users['viewer'], $bounds + ['media_type' => 'photo']);
if ($photos['total_count'] !== 1 || (int)$photos['items'][0]['id'] !== $photoId) {
  throw new RuntimeException('Viewport discovery did not filter photo memories independently of Story/Kalıcı.');
}

$add('stranger', 'East of dateline', 0.0, 179.5);
$add('stranger', 'West of dateline', 0.0, -179.5);
$dateline = ben_memory_map_discover($pdo, $users['viewer'], [
  'south' => -1.0,
  'west' => 170.0,
  'north' => 1.0,
  'east' => -170.0,
]);
if ($dateline['total_count'] !== 2) {
  throw new RuntimeException('Antimeridian-crossing viewport did not include both longitude ranges.');
}

$invalidRejected = false;
try {
  ben_memory_map_discover($pdo, $users['viewer'], [
    'south' => 43,
    'west' => 28,
    'north' => 40,
    'east' => 30,
  ]);
} catch (DomainException $error) {
  $invalidRejected = (int)$error->getCode() === 422;
}
if (!$invalidRejected) {
  throw new RuntimeException('Viewport discovery accepted invalid bounds.');
}

echo "Memory map discovery enforces viewport, privacy, expiry, filters, count, cursor and antimeridian rules.\n";
