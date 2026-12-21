<?php
declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
  fwrite(STDERR, "This reminder dispatcher must run from the CLI.\n");
  exit(1);
}

require_once __DIR__ . '/../core/database.php';
require_once __DIR__ . '/../core/schema.php';
require_once __DIR__ . '/../modules/world/events.php';

try {
  $pdo = db();
  ben_migrate($pdo);
  $processed = ben_world_event_dispatch_due_reminders($pdo, 100);
  fwrite(STDOUT, sprintf(
    "[%s] BEN WORLD event reminders delivered: %d\n",
    gmdate('Y-m-d H:i:s'),
    $processed
  ));
} catch (Throwable $error) {
  fwrite(STDERR, "BEN WORLD event reminder dispatch failed: " . $error->getMessage() . "\n");
  exit(1);
}
