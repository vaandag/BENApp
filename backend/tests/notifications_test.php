<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/notifications.php';
require __DIR__ . '/../public/lib/notification_engine.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);
$pdo->exec("INSERT INTO users(id,username,email,password_hash) VALUES
  (1,'alice','alice@example.test','x'),
  (2,'bob','bob@example.test','x'),
  (3,'carol','carol@example.test','x')");
$pdo->exec("INSERT INTO memories(id,user_id,title,privacy) VALUES
  (10,2,'Public memory','public'),
  (11,2,'Private memory','private')");
$pdo->exec("INSERT INTO admin_announcements(id,admin_user_id,audience,title,body)
  VALUES (20,2,'all','BEN duyurusu','Merhaba')");
$pdo->exec("INSERT INTO comments(id,memory_id,user_id,body)
  VALUES (30,10,2,'İlk yorum')");
$insert = $pdo->prepare(
  'INSERT INTO notifications(user_id,type,text,is_read,target_type,target_id,actor_user_id,target_comment_id)
   VALUES(?,?,?,?,?,?,?,?)'
);
$insert->execute([1,'like','Yeni beğeni',0,'memory',10,3,null]);
$insert->execute([1,'announcement',"BEN duyurusu\nMerhaba",0,'announcement',20,2,null]);
$insert->execute([1,'follow','Yeni takipçi',1,'user',3,3,null]);
$insert->execute([1,'message','Yeni mesaj',0,'user',3,3,null]);
$insert->execute([1,'comment_like','Yorum beğenisi',0,'memory',10,3,30]);
$insert->execute([1,'like','Özel anı bildirimi',0,'memory',11,2,null]);
$insert->execute([2,'comment','Başka kullanıcı bildirimi',0,'memory',10,1,null]);

if (ben_unread_notification_count($pdo, 1) !== 4 ||
    ben_unread_notification_count($pdo, 2) !== 1 ||
    ben_unread_notification_count($pdo, 999) !== 0 ||
    ben_unread_notification_count($pdo, 0) !== 0) {
  throw new RuntimeException('Unread notification counts or target visibility are incorrect.');
}
if ((int)$pdo->query('SELECT COUNT(*) FROM notifications WHERE user_id=1')->fetchColumn() !== 4) {
  throw new RuntimeException('Private or inaccessible content notifications were not pruned.');
}
$pdo->exec('DELETE FROM comments WHERE id=30');
ben_prune_notifications($pdo, 1);
if ((int)$pdo->query("SELECT COUNT(*) FROM notifications WHERE user_id=1 AND type='comment_like'")->fetchColumn() !== 0) {
  throw new RuntimeException('Notifications linked to a deleted comment were not pruned.');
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
    (int)$feed['unread_count'] !== 3) {
  throw new RuntimeException('Incremental notification feed returned an invalid cursor or account scope.');
}
$next = ben_notification_feed($pdo, 1, (int)$feed['next_cursor'], 20);
if (count($next['items']) !== 2 || (int)$next['items'][0]['id'] !== 3 || (int)$next['items'][1]['id'] !== 7) {
  throw new RuntimeException('Incremental notification cursor did not continue from the previous page.');
}
echo "Notification counts, destination pruning, device registry and incremental feed are correct.\\n";
