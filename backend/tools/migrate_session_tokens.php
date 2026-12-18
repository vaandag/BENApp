<?php
declare(strict_types=1);

if (PHP_SAPI !== 'cli') {
  http_response_code(404);
  exit;
}

require __DIR__ . '/../core/database.php';
require __DIR__ . '/../core/auth.php';

$pdo = db();
$batchSize = 500;
$processed = 0;

do {
  $batch = ben_migrate_legacy_session_token_batch($pdo, $batchSize);
  $processed += $batch;
} while ($batch === $batchSize);

fwrite(STDOUT, "Legacy session rows processed: {$processed}\n");
