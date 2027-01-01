<?php
declare(strict_types=1);

require_once __DIR__ . '/../core/http.php';
require_once __DIR__ . '/../public/db.php';
require_once __DIR__ . '/../public/lib/schema.php';
require_once __DIR__ . '/../public/lib/notification_engine.php';

$limit = 50;
foreach (array_slice($argv, 1) as $argument) {
  if (str_starts_with($argument, '--limit=')) {
    $limit = (int)substr($argument, strlen('--limit='));
  }
}
$limit = max(1, min(100, $limit));

try {
  $pdo = db();
  ben_migrate($pdo);
  $result = ben_notification_dispatch_pending($pdo, $limit);
  echo json_encode($result, JSON_UNESCAPED_SLASHES) . PHP_EOL;
  exit(0);
} catch (Throwable $error) {
  error_log('[BEN PUSH WORKER] ' . get_class($error));
  fwrite(STDERR, "Push worker failed. Check the server error log.\n");
  exit(1);
}
