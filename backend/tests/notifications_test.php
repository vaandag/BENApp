<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/notifications.php';
require __DIR__ . '/../public/lib/notification_engine.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);
$insert = $pdo->prepare(
  'INSERT INTO notifications(
     user_id,type,text,is_read,target_type,target_id,actor_user_id,target_comment_id
   ) VALUES(?,?,?,?,?,?,?,?)'
);
$insert->execute([1,'like','Yeni beğeni',0,'memory',41,9,null]);
$insert->execute([1,'announcement',"BEN duyurusu\nMerhaba",0,'announcement',2,9,null]);
$insert->execute([1,'follow','Yeni takipçi',1,'user',3,3,null]);
$insert->execute([1,'comment_reply','Yeni yanıt',0,'memory',55,4,101]);
$insert->execute([2,'comment','Başka kullanıcı bildirimi',0,'memory',70,1,202]);

if (ben_unread_notification_count($pdo, 1) !== 3 ||
    ben_unread_notification_count($pdo, 2) !== 1 ||
    ben_unread_notification_count($pdo, 999) !== 0 ||
    ben_unread_notification_count($pdo, 0) !== 0) {
  throw new RuntimeException('Unread notification counts are not isolated by user/read status.');
}
$registered = ben_notification_register_device($pdo, 1, 'install-identifier-0001', 'ios', 'Test iPhone');
if (($registered['registered'] ?? false) !== true) {
  throw new RuntimeException('A valid iOS installation was not registered.');
}
$android = ben_notification_register_device($pdo, 2, 'install-identifier-0002', 'android', 'Test Android');
if (($android['platform'] ?? '') !== 'android') {
  throw new RuntimeException('A valid Android installation was not registered.');
}
$feed = ben_notification_feed($pdo, 1, 0, 2);
if (count($feed['items']) !== 2 ||
    (int)$feed['items'][0]['id'] !== 1 ||
    (int)$feed['next_cursor'] !== 2 ||
    (int)$feed['unread_count'] !== 3 ||
    $feed['items'][0]['target_type'] !== 'memory' ||
    (int)$feed['items'][0]['target_id'] !== 41 ||
    (int)$feed['items'][0]['actor_user_id'] !== 9 ||
    $feed['items'][0]['target_comment_id'] !== null) {
  throw new RuntimeException('Incremental notification feed lost target metadata or account cursor.');
}
$next = ben_notification_feed($pdo, 1, (int)$feed['next_cursor'], 20);
if (count($next['items']) !== 2 ||
    (int)$next['items'][0]['id'] !== 3 ||
    $next['items'][1]['type'] !== 'comment_reply' ||
    $next['items'][1]['target_type'] !== 'memory' ||
    (int)$next['items'][1]['target_id'] !== 55 ||
    (int)$next['items'][1]['actor_user_id'] !== 4 ||
    (int)$next['items'][1]['target_comment_id'] !== 101) {
  throw new RuntimeException('Incremental notification cursor did not preserve all destination fields.');
}

// A bilateral block hides the blocked actor's notifications and unread count.
// The raw cursor still advances across hidden-only pages.
$pdo->prepare('INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(1,9)')
  ->execute();
if (ben_unread_notification_count($pdo, 1) !== 1) {
  throw new RuntimeException('Unread notification count included an actor hidden by Trust blocks.');
}
$hiddenPage = ben_notification_feed($pdo, 1, 0, 2);
if ($hiddenPage['items'] !== [] || (int)$hiddenPage['next_cursor'] !== 2 ||
    (int)$hiddenPage['unread_count'] !== 1) {
  throw new RuntimeException('Hidden-only notification page failed to filter or advance its cursor.');
}
$visibleAfterBlock = ben_notification_feed(
  $pdo, 1, (int)$hiddenPage['next_cursor'], 20
);
if (count($visibleAfterBlock['items']) !== 2 ||
    (int)$visibleAfterBlock['items'][0]['id'] !== 3 ||
    (int)$visibleAfterBlock['items'][1]['id'] !== 4 ||
    array_key_exists('actor_visible', $visibleAfterBlock['items'][0])) {
  throw new RuntimeException('Notification feed leaked blocked actors or exposed an internal filter field.');
}

if (ben_mark_notification_read($pdo, 1, 1)) {
  throw new RuntimeException('A notification from a blocked actor was marked read by ID.');
}
$blockedReadStates = $pdo->query(
  'SELECT id,is_read FROM notifications WHERE id IN (1,2) ORDER BY id'
)->fetchAll(PDO::FETCH_KEY_PAIR);
if ((int)($blockedReadStates[1] ?? -1) !== 0 ||
    (int)($blockedReadStates[2] ?? -1) !== 0) {
  throw new RuntimeException('A hidden notification changed read state through the ID action.');
}
if (!ben_mark_notification_read($pdo, 1, 4) ||
    ben_unread_notification_count($pdo, 1) !== 0) {
  throw new RuntimeException('A visible notification could not be marked read.');
}

$pdo->prepare('UPDATE notifications SET is_read=0 WHERE id=4')->execute();
$markedVisible = ben_mark_all_notifications_read($pdo, 1);
$readStates = $pdo->query(
  'SELECT id,is_read FROM notifications WHERE user_id=1 ORDER BY id'
)->fetchAll(PDO::FETCH_KEY_PAIR);
if ($markedVisible !== 1 ||
    (int)($readStates[1] ?? -1) !== 0 ||
    (int)($readStates[2] ?? -1) !== 0 ||
    (int)($readStates[3] ?? -1) !== 1 ||
    (int)($readStates[4] ?? -1) !== 1 ||
    ben_unread_notification_count($pdo, 1) !== 0) {
  throw new RuntimeException('Bulk read did not preserve hidden notifications and update visible unread items only.');
}

echo "Notification counts, device registry and incremental feed are scoped and cursor-safe.\\n";
