<?php
declare(strict_types=1);

require_once __DIR__ . '/../modules/trust/content_filter.php';

require_once __DIR__ . '/../modules/progression/routes.php';

/**
 * BEN API composition root.
 *
 * Keeps the public HTTP adapter independent from individual domain route
 * dispatchers. Dispatch order is intentional: preserve existing endpoint
 * precedence and the exact request/response behavior of each module.
 */
function ben_dispatch_api_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input,
  array $query,
  array $post,
  string $privateMediaDir
): void {
  ben_dispatch_identity_routes($pdo, $path, $method, $input);
  ben_dispatch_memory_routes($pdo, $path, $method, $input, $query, $privateMediaDir);
  ben_dispatch_trust_routes($pdo, $path, $method, $input, $query);
  ben_dispatch_social_routes($pdo, $path, $method, $input, $query);
  ben_dispatch_social_comment_routes($pdo, $path, $method, $input);
  ben_dispatch_progression_routes($pdo, $path, $method);
  ben_dispatch_connect_routes($pdo, $path, $method, $input, $query, $post);
  ben_dispatch_connect_live_routes($pdo, $path, $method, $input, $query);
  ben_dispatch_connect_aux_routes($pdo, $path, $method, $input, $query);
  ben_dispatch_connect_admin_routes($pdo, $path, $method, $input, $query);
  ben_dispatch_economy_routes($pdo, $path, $method, $input, $query);
  ben_dispatch_media_upload_routes($pdo, $path, $method, $input);
  ben_dispatch_world_routes($pdo, $path, $method, $query, $input);
}
