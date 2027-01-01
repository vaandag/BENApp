<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/notification_engine.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$testPushToken = 'fcm-test-token-0123456789abcdef0123456789';
$registered = ben_notification_register_device(
  $pdo, 1, 'install-identifier-0001', 'ios', 'Test iPhone', $testPushToken
);
if (($registered['registered'] ?? false) !== true ||
    ($registered['push_registered'] ?? false) !== true) {
  throw new RuntimeException('A valid iOS installation was not registered for push delivery.');
}

$android = ben_notification_register_device(
  $pdo, 2, 'install-identifier-0002', 'android', 'Test Android'
);
if (($android['platform'] ?? '') !== 'android') {
  throw new RuntimeException('A valid Android installation was not registered.');
}

$storedPushToken = $pdo->query(
  "SELECT push_token FROM notification_devices WHERE device_id='install-identifier-0001'"
)->fetchColumn();
if ($storedPushToken !== $testPushToken) {
  throw new RuntimeException('The push token was not stored on its device installation.');
}

$replacement = ben_notification_register_device(
  $pdo, 3, 'install-identifier-0003', 'android', 'Replacement device', $testPushToken
);
$oldDeviceToken = $pdo->query(
  "SELECT push_token FROM notification_devices WHERE device_id='install-identifier-0001'"
)->fetchColumn();
if (($replacement['push_registered'] ?? false) !== true ||
    ($oldDeviceToken !== false && $oldDeviceToken !== null && $oldDeviceToken !== '')) {
  throw new RuntimeException('The same push token remained attached to multiple installations.');
}

$pushInsert = $pdo->prepare(
  "INSERT INTO notifications(user_id,type,text,target_type,target_id,actor_user_id)
   VALUES(?,?,?,?,?,?)"
);
$pushInsert->execute([3, 'message', 'Push queue test', 'user', 2, 2]);
$pushNotificationId = (int)$pdo->lastInsertId();
$queuedPushId = (int)$pdo->query(
  'SELECT notification_id FROM notification_push_outbox WHERE notification_id=' . $pushNotificationId
)->fetchColumn();
if ($queuedPushId !== $pushNotificationId) {
  throw new RuntimeException('A notification was not queued for remote push delivery.');
}

echo "Push device registration and notification outbox queue work.\n";
