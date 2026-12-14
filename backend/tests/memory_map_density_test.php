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

$insert = $pdo->prepare(
  'INSERT INTO memories(user_id,title,body,lat,lng,media_type,privacy,post_type,expires_at)
   VALUES(?,?,?,?,?,?,?,?,?)'
);
$add = static function (
  string $owner,
  string $title,
  float $lat,
  float $lng,
  string $privacy = 'public',
  string $postType = 'memory',
  ?string $expiresAt = null,
  string $mediaType = 'text'
) use ($insert, $users): void {
  $insert->execute([
    $users[$owner], $title, '', $lat, $lng, $mediaType, $privacy, $postType, $expiresAt,
  ]);
};

$add('stranger', 'Public A', 41.01, 29.01);
$add('followed', 'Follower-only B', 41.02, 29.02, 'followers');
$add('viewer', 'Private C', 41.03, 29.03, 'private');
$add('stranger', 'Active story D', 41.04, 29.04, 'public', 'story',
  gmdate('Y-m-d H:i:s', time() + 3600));
$add('stranger', 'Second cell', 41.21, 29.21);
$add('blocked', 'Blocked author', 41.05, 29.05);
$add('stranger', 'Follower-only stranger', 41.06, 29.06, 'followers');
$add('stranger', 'Private stranger', 41.07, 29.07, 'private');
$add('stranger', 'Expired story', 41.08, 29.08, 'public', 'story',
  gmdate('Y-m-d H:i:s', time() - 3600));

$query = [
  'south' => 40.0,
  'west' => 28.0,
  'north' => 42.0,
  'east' => 30.0,
  'cell_size' => 0.1,
  'limit' => 240,
];
$density = ben_memory_map_density($pdo, $users['viewer'], $query);
$counts = array_map(static fn(array $cell): int => $cell['count'], $density['cells']);
rsort($counts);
if ($density['total_count'] !== 5 || $counts !== [4, 1] ||
    array_sum($counts) !== $density['total_count'] ||
    (float)$density['cell_size'] !== 0.1) {
  throw new RuntimeException('Memory density aggregation exposed unauthorized rows or lost visible memory counts.');
}

$stories = ben_memory_map_density(
  $pdo,
  $users['viewer'],
  $query + ['post_type' => 'story']
);
if ($stories['total_count'] !== 1 ||
    count($stories['cells']) !== 1 ||
    $stories['cells'][0]['count'] !== 1) {
  throw new RuntimeException('Memory density story filter did not exclude expired or non-story memories.');
}

$bounded = ben_memory_map_density(
  $pdo,
  $users['viewer'],
  array_merge($query, ['south' => 41.0, 'north' => 41.1])
);
if ($bounded['total_count'] !== 4 || array_sum(array_column($bounded['cells'], 'count')) !== 4) {
  throw new RuntimeException('Memory density ignored viewport bounds.');
}

$invalidRejected = false;
try {
  ben_memory_map_density(
    $pdo,
    $users['viewer'],
    array_merge($query, ['cell_size' => 0])
  );
} catch (DomainException $error) {
  $invalidRejected = (int)$error->getCode() === 422;
}
if (!$invalidRejected) {
  throw new RuntimeException('Memory density accepted an invalid cell size.');
}

// A sparse viewport with more unique groups than the API limit must be
// represented completely by progressively coarser cells.
for ($i = 0; $i < 320; $i++) {
  $lat = -70.0 + (int)floor($i / 20) * 0.5;
  $lng = -160.0 + ($i % 20) * 0.5;
  $add('stranger', 'Sparse point ' . $i, $lat, $lng);
}
$sparse = ben_memory_map_density(
  $pdo,
  $users['viewer'],
  [
    'south' => -90,
    'west' => -180,
    'north' => 90,
    'east' => 180,
    'cell_size' => 0.001,
    'limit' => 20,
  ]
);
$sparseCellTotal = array_sum(array_column($sparse['cells'], 'count'));
if ($sparse['total_count'] !== 325 ||
    count($sparse['cells']) > 20 ||
    $sparseCellTotal !== $sparse['total_count'] ||
    (float)$sparse['cell_size'] <= 0.001) {
  throw new RuntimeException('Adaptive memory density dropped sparse cells or exceeded the response cap.');
}

$singleCell = ben_memory_map_density(
  $pdo,
  $users['viewer'],
  [
    'south' => -90,
    'west' => -180,
    'north' => 90,
    'east' => 180,
    'cell_size' => 0.001,
    'limit' => 1,
  ]
);
if (count($singleCell['cells']) !== 1 ||
    array_sum(array_column($singleCell['cells'], 'count')) !== 325) {
  throw new RuntimeException('Adaptive memory density failed to converge for a one-cell response cap.');
}

$add('stranger', 'Photo density point', 41.10, 29.20, 'public', 'memory', null, 'photo');
$photoDensity = ben_memory_map_density($pdo, $users['viewer'], $query + ['media_type' => 'photo']);
if ($photoDensity['total_count'] !== 1 || count($photoDensity['cells']) !== 1 || $photoDensity['cells'][0]['count'] !== 1) {
  throw new RuntimeException('Density filter did not isolate photo memories independently of Story/Kalıcı.');
}

echo "Memory map density aggregates only authorized, active memories by viewport cell.\n";
