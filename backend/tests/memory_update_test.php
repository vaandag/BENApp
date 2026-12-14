<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/memories.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$insertUser = $pdo->prepare(
  'INSERT INTO users(username,email,password_hash) VALUES(?,?,?)'
);
$insertUser->execute(['owner', 'owner@example.test', password_hash('test', PASSWORD_DEFAULT)]);
$ownerId = (int)$pdo->lastInsertId();
$insertUser->execute(['other', 'other@example.test', password_hash('test', PASSWORD_DEFAULT)]);
$otherId = (int)$pdo->lastInsertId();

$insertMemory = $pdo->prepare(
  "INSERT INTO memories(user_id,title,body,media_type,privacy,post_type,media_url,tags)
   VALUES(?,?,?,?,?,?,?,?)"
);
$insertMemory->execute([
  $ownerId,
  'Before',
  'Old body',
  'text',
  'public',
  'memory',
  '/api/media/keep.jpg',
  '[]',
]);
$memoryId = (int)$pdo->lastInsertId();

ben_update_memory($pdo, $memoryId, $ownerId, [
  'title' => 'After',
  'body' => 'Updated body',
  'privacy' => 'followers',
  'tags' => ['BEN', '#Istanbul', 'ben'],
  'text_card_style' => 'ocean',
]);

$row = $pdo->query('SELECT * FROM memories WHERE id=' . $memoryId)->fetch(PDO::FETCH_ASSOC);
$tags = json_decode((string)$row['tags'], true);
if ($row['title'] !== 'After' || $row['body'] !== 'Updated body' ||
    $row['privacy'] !== 'followers' || $row['text_card_style'] !== 'ocean' || $tags !== ['ben', 'istanbul'] ||
    $row['media_url'] !== '/api/media/keep.jpg' || $row['post_type'] !== 'memory') {
  throw new RuntimeException('Owner memory edit did not persist the expected editable fields.');
}

try {
  ben_update_memory($pdo, $memoryId, $otherId, [
    'title' => 'Hijack',
    'body' => 'Not allowed',
    'privacy' => 'public',
    'tags' => [],
  ]);
  throw new RuntimeException('A non-owner was able to edit a memory.');
} catch (DomainException $error) {
  if ((int)$error->getCode() !== 404) throw $error;
}

try {
  ben_update_memory($pdo, $memoryId, $ownerId, [
    'title' => 'Invalid',
    'body' => '',
    'privacy' => 'world',
    'tags' => [],
  ]);
  throw new RuntimeException('Invalid privacy was accepted.');
} catch (DomainException $error) {
  if ((int)$error->getCode() !== 422) throw $error;
}

echo "Memory edits persist, retain immutable media fields, and enforce owner authorization.\n";
