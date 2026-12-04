<?php
declare(strict_types=1);

require_once __DIR__ . '/service.php';

/**
 * BEN Progression API. The rank response stays compatible with existing apps.
 */
function ben_dispatch_progression_routes(
  PDO $pdo,
  string $path,
  string $method
): void {
  if ($path === 'rank' && $method === 'GET') {
    $userId = ben_require_user_id($pdo);
    ben_json(ben_progression_summary($pdo, $userId));
  }
}
