<?php
declare(strict_types=1);

$GLOBALS['ben_router_calls'] = [];

function ben_router_record(string $name, array $args): void {
  $GLOBALS['ben_router_calls'][] = [$name, $args];
}

function ben_dispatch_identity_routes(PDO $pdo, string $path, string $method, array $input): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_memory_routes(PDO $pdo, string $path, string $method, array $input, array $query, string $mediaDir): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_trust_routes(PDO $pdo, string $path, string $method, array $input, array $query): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_social_routes(PDO $pdo, string $path, string $method, array $input, array $query): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_social_comment_routes(PDO $pdo, string $path, string $method, array $input): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_social_progress_routes(PDO $pdo, string $path, string $method): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_connect_routes(PDO $pdo, string $path, string $method, array $input, array $query, array $post): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_connect_live_routes(PDO $pdo, string $path, string $method, array $input, array $query): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_connect_aux_routes(PDO $pdo, string $path, string $method, array $input, array $query): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_connect_admin_routes(PDO $pdo, string $path, string $method, array $input, array $query): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_economy_routes(PDO $pdo, string $path, string $method, array $input, array $query): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_media_upload_routes(PDO $pdo, string $path, string $method, array $input): void {
  ben_router_record(__FUNCTION__, func_get_args());
}
function ben_dispatch_world_routes(PDO $pdo, string $path, string $method, array $query): void {
  ben_router_record(__FUNCTION__, func_get_args());
}

require __DIR__ . '/../core/api_router.php';

$pdo = new PDO('sqlite::memory:');
$input = ['sample' => 'body'];
$query = ['q' => 'sample'];
$post = ['legacy' => 'post'];
$mediaDir = '/private/media';

ben_dispatch_api_routes($pdo, 'health-check', 'GET', $input, $query, $post, $mediaDir);

$expected = [
  'ben_dispatch_identity_routes',
  'ben_dispatch_memory_routes',
  'ben_dispatch_trust_routes',
  'ben_dispatch_social_routes',
  'ben_dispatch_social_comment_routes',
  'ben_dispatch_social_progress_routes',
  'ben_dispatch_connect_routes',
  'ben_dispatch_connect_live_routes',
  'ben_dispatch_connect_aux_routes',
  'ben_dispatch_connect_admin_routes',
  'ben_dispatch_economy_routes',
  'ben_dispatch_media_upload_routes',
  'ben_dispatch_world_routes',
];
$actual = array_column($GLOBALS['ben_router_calls'], 0);
if ($actual !== $expected) {
  throw new RuntimeException('API domain dispatch order changed unexpectedly.');
}

$memoryArgs = $GLOBALS['ben_router_calls'][1][1];
if ($memoryArgs[4] !== $query || $memoryArgs[5] !== $mediaDir) {
  throw new RuntimeException('Memory dispatcher did not receive its query and media directory.');
}
$connectArgs = $GLOBALS['ben_router_calls'][6][1];
if ($connectArgs[4] !== $query || $connectArgs[5] !== $post) {
  throw new RuntimeException('Connect dispatcher did not receive the query and POST payload.');
}

echo "BEN API router preserves domain dispatch order and request context.\n";
