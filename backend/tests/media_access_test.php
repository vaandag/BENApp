<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/media_access.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
ben_migrate($pdo);

$user = $pdo->prepare('INSERT INTO users(id,username,email,password_hash) VALUES(?,?,?,?)');
foreach ([
  [1, 'owner', 'owner@example.test'],
  [2, 'follower', 'follower@example.test'],
  [3, 'stranger', 'stranger@example.test'],
  [4, 'blocked-viewer', 'blocked-viewer@example.test'],
  [5, 'blocking-viewer', 'blocking-viewer@example.test'],
] as [$id, $name, $email]) {
  $user->execute([$id, $name, $email, 'hash']);
}

$pdo->exec("INSERT INTO follows(follower_id,following_id) VALUES(2,1)");
$pdo->exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(1,4),(5,1)");
$pdo->exec("INSERT INTO memories(id,user_id,title,body,privacy,media_url,expires_at) VALUES
  (11,1,'Public','Public','public','/api/media/public.jpg',NULL),
  (12,1,'Followers','Followers','followers','/api/media/followers.jpg',NULL),
  (13,1,'Private','Private','private','/api/media/private.jpg',NULL),
  (14,1,'Expired','Expired','public','/api/media/expired.jpg','2000-01-01 00:00:00'),
  (15,1,'Legacy absolute','Legacy','public','https://old.example.test/api/media/legacy.jpg',NULL),
  (16,1,'Similar name','Not the same','public','/api/media/legacy.jpg.backup',NULL)");

$expect = static function (bool $actual, bool $expected, string $case): void {
  if ($actual !== $expected) {
    throw new RuntimeException($case . ': expected ' . ($expected ? 'visible' : 'hidden'));
  }
};

$expect(ben_media_is_visible($pdo, '/api/media/public.jpg', 3), true, 'Public media');
$expect(ben_media_is_visible($pdo, '/api/media/public.jpg', 1), true, 'Owner sees public media');
$expect(ben_media_is_visible($pdo, '/api/media/followers.jpg', 2), true, 'Follower sees followers media');
$expect(ben_media_is_visible($pdo, '/api/media/followers.jpg', 3), false, 'Stranger cannot see followers media');
$expect(ben_media_is_visible($pdo, '/api/media/private.jpg', 1), true, 'Owner sees private media');
$expect(ben_media_is_visible($pdo, '/api/media/private.jpg', 2), false, 'Follower cannot see private media');
$expect(ben_media_is_visible($pdo, '/api/media/expired.jpg', 1), false, 'Expired media is unavailable');
$expect(ben_media_is_visible($pdo, '/api/media/public.jpg', 4), false, 'Viewer blocked by author cannot see media');
$expect(ben_media_is_visible($pdo, '/api/media/public.jpg', 5), false, 'Viewer blocking author cannot see media');
$expect(ben_media_is_visible($pdo, '/api/media/legacy.jpg', 3), true, 'Legacy absolute URL remains supported');
$expect(ben_media_is_visible($pdo, '/api/media/legacy.jpg.back', 3), false, 'Similar prefix does not authorize media');
$expect(ben_media_is_visible($pdo, '/api/media/public.jpg', 0), false, 'Anonymous viewer cannot see protected media');

$directory = sys_get_temp_dir() . '/ben_media_cleanup_' . bin2hex(random_bytes(5));
if (!mkdir($directory, 0775, true)) {
  throw new RuntimeException('Could not create temporary media directory.');
}
try {
  $mediaFile = $directory . '/u_1_orphan.jpg';
  file_put_contents($mediaFile, 'image bytes');
  $pdo->exec("INSERT INTO memories(id,user_id,title,body,privacy,media_url) VALUES
    (17,1,'Shared','Shared','public','/api/media/u_1_orphan.jpg'),
    (18,1,'Shared again','Shared','public','https://old.example.test/api/media/u_1_orphan.jpg')");

  $pdo->exec('DELETE FROM memories WHERE id=17');
  $expect(ben_cleanup_unreferenced_media($pdo, '/api/media/u_1_orphan.jpg', $directory), false, 'Shared media is retained');
  $expect(is_file($mediaFile), true, 'Shared file still exists');

  $pdo->exec('DELETE FROM memories WHERE id=18');
  $expect(ben_cleanup_unreferenced_media($pdo, 'https://old.example.test/api/media/u_1_orphan.jpg', $directory), true, 'Unreferenced media is deleted');
  $expect(is_file($mediaFile), false, 'Orphan file is removed');
} finally {
  if (is_dir($directory)) {
    foreach (new DirectoryIterator($directory) as $file) {
      if (!$file->isDot() && $file->isFile()) @unlink($file->getPathname());
    }
    @rmdir($directory);
  }
}

echo "BEN media access tests passed." . PHP_EOL;
