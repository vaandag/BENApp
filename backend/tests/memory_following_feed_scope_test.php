<?php
declare(strict_types=1);

require_once __DIR__ . '/../modules/memories/routes.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->exec('CREATE TABLE follows (follower_id INTEGER NOT NULL, following_id INTEGER NOT NULL)');
$pdo->exec('CREATE TABLE memories (id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL, privacy TEXT NOT NULL)');

$pdo->exec('INSERT INTO follows (follower_id, following_id) VALUES (1, 2), (1, 4)');
$pdo->exec(
  "INSERT INTO memories (id, user_id, privacy) VALUES
    (101, 1, 'public'),
    (102, 2, 'public'),
    (103, 3, 'public'),
    (104, 4, 'private'),
    (105, 4, 'followers')"
);

$followingIds = array_map(
  'intval',
  $pdo->query(
    'SELECT m.id FROM memories m WHERE 1=1' .
    ben_memory_feed_scope_sql(1, 'following') .
    ' ORDER BY m.id'
  )->fetchAll(PDO::FETCH_COLUMN)
);

if ($followingIds !== [102, 105]) {
  throw new RuntimeException(
    'Following must include only followed accounts visible to the viewer; got: ' .
    json_encode($followingIds)
  );
}

$discoverIds = array_map(
  'intval',
  $pdo->query(
    'SELECT m.id FROM memories m WHERE 1=1' .
    ben_memory_feed_scope_sql(1, 'discover') .
    ' ORDER BY m.id'
  )->fetchAll(PDO::FETCH_COLUMN)
);

if ($discoverIds !== [101, 102, 103, 105]) {
  throw new RuntimeException(
    'Discover must retain public content and the viewer own posts; got: ' .
    json_encode($discoverIds)
  );
}

echo "Following excludes the viewer own posts while Discover keeps them.\n";
