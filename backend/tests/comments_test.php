<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/comments.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
ben_migrate($pdo);

$user = $pdo->prepare('INSERT INTO users(id,username,email,password_hash) VALUES(?,?,?,?)');
$user->execute([1,'memory-owner','owner@example.test','hash']);
$user->execute([2,'comment-author','author@example.test','hash']);
$user->execute([3,'viewer','viewer@example.test','hash']);

$pdo->exec("INSERT INTO memories(id,user_id,title,body,privacy) VALUES
  (11,1,'Public memory','Visible','public'),
  (12,1,'Private memory','Hidden','private')");
$pdo->exec("INSERT INTO comments(id,memory_id,user_id,body) VALUES
  (101,11,2,'Public comment'),
  (102,12,2,'Private comment')");

$replyId = ben_create_comment($pdo, 11, 3, 'A reply to the public comment', 101);
$reply = $pdo->prepare('SELECT memory_id,user_id,parent_comment_id,body FROM comments WHERE id=?');
$reply->execute([$replyId]);
$replyRow = $reply->fetch();
if ((int)$replyRow['memory_id'] !== 11 || (int)$replyRow['user_id'] !== 3 ||
    (int)$replyRow['parent_comment_id'] !== 101 || $replyRow['body'] !== 'A reply to the public comment') {
  throw new RuntimeException('A reply was not persisted against its parent comment.');
}
$replyNotice = $pdo->query(
  "SELECT user_id,type,text,target_type,target_id,actor_user_id,target_comment_id
   FROM notifications ORDER BY id DESC LIMIT 1"
)->fetch();
if ((int)$replyNotice['user_id'] !== 2 || $replyNotice['type'] !== 'comment_reply' ||
    !str_contains($replyNotice['text'], 'yanıt verdi.') ||
    $replyNotice['target_type'] !== 'memory' ||
    (int)$replyNotice['target_id'] !== 11 ||
    (int)$replyNotice['actor_user_id'] !== 3 ||
    (int)$replyNotice['target_comment_id'] !== $replyId) {
  throw new RuntimeException('A reply did not notify the parent comment author.');
}
$wrongParentRejected = false;
try {
  ben_create_comment($pdo, 11, 3, 'Wrong thread', 102);
} catch (DomainException $error) {
  $wrongParentRejected = (int)$error->getCode() === 404;
}
if (!$wrongParentRejected) {
  throw new RuntimeException('A comment from another memory was accepted as a reply parent.');
}

$first = ben_toggle_comment_like($pdo, 101, 3);
if (($first['active'] ?? false) !== true || ($first['count'] ?? 0) !== 1) {
  throw new RuntimeException('A visible comment reaction was not created.');
}
$notice = $pdo->query(
  "SELECT user_id,type,text,target_type,target_id,actor_user_id,target_comment_id
   FROM notifications ORDER BY id DESC LIMIT 1"
)->fetch();
if ((int)$notice['user_id'] !== 2 ||
    $notice['type'] !== 'comment_like' ||
    !str_contains($notice['text'], 'yorumunu beğendi.') ||
    $notice['target_type'] !== 'memory' ||
    (int)$notice['target_id'] !== 11 ||
    (int)$notice['actor_user_id'] !== 3 ||
    (int)$notice['target_comment_id'] !== 101) {
  throw new RuntimeException('Comment author notification was not created correctly.');
}

$second = ben_toggle_comment_like($pdo, 101, 3);
if (($second['active'] ?? true) !== false || ($second['count'] ?? -1) !== 0) {
  throw new RuntimeException('A second reaction did not remove the existing like.');
}

$privateRejected = false;
try {
  ben_toggle_comment_like($pdo, 102, 3);
} catch (DomainException $error) {
  $privateRejected = (int)$error->getCode() === 404;
}
if (!$privateRejected) {
  throw new RuntimeException('A private-memory comment was liked by an unrelated user.');
}

$pdo->prepare('INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(?,?)')
  ->execute([3,2]);
$blockedRejected = false;
try {
  ben_toggle_comment_like($pdo, 101, 3);
} catch (DomainException $error) {
  $blockedRejected = (int)$error->getCode() === 404;
}
if (!$blockedRejected) {
  throw new RuntimeException('A blocked comment author reaction was not denied.');
}

echo "Comment reactions are persisted, reversible, notification-aware and privacy-safe.\n";
