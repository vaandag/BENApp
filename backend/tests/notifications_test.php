<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/notifications.php';
require __DIR__ . '/../public/lib/notification_engine.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);
$insert = $pdo->prepare('INSERT INTO notifications(user_id,type,text,is_read) VALUES(?,?,?,?)');
$insert->execute([1,'like','Yeni beğeni',0]);
$insert->execute([1,'announcement',"BEN duyurusu\nMerhaba",0]);
$insert->execute([1,'follow','Yeni takipçi',1]);
$insert->execute([2,'comment','Başka kullanıcı bildirimi',0]);

if (ben_unread_notification_count($pdo, 1) !== 2 ||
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
    (int)$feed['unread_count'] !== 2) {
  throw new RuntimeException('Incremental notification feed returned an invalid cursor or account scope.');
}
$next = ben_notification_feed($pdo, 1, (int)$feed['next_cursor'], 20);
if (count($next['items']) !== 1 || (int)$next['items'][0]['id'] !== 3) {
  throw new RuntimeException('Incremental notification cursor did not continue from the previous page.');
}
echo "Notification counts, device registry and incremental feed are scoped and cursor-safe.\\n";
