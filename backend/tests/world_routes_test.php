<?php
declare(strict_types=1);

final class BenWorldRouteResponse extends RuntimeException {
  public function __construct(
    public readonly int $status,
    public readonly array $payload
  ) {
    parent::__construct('BEN route response captured by test.');
  }
}

$GLOBALS['ben_world_test_admin'] = true;

function ben_require_user_id(PDO $pdo): int {
  return 42;
}

function ben_is_admin_user(int $userId): bool {
  return $userId === 42 && $GLOBALS['ben_world_test_admin'] === true;
}

function ben_enforce_rate_limit(
  PDO $pdo,
  string $key,
  int $limit,
  int $windowSeconds
): void {
  // Rate limiting is covered by the HTTP integration layer, not this route unit test.
}

function ben_json(array $payload): void {
  throw new BenWorldRouteResponse(200, $payload);
}

function ben_ok(array $payload = []): void {
  throw new BenWorldRouteResponse(200, ['ok' => true] + $payload);
}

function ben_error(
  string $message,
  int $status = 400,
  string $code = 'ERROR'
): void {
  throw new BenWorldRouteResponse($status, [
    'ok' => false,
    'message' => $message,
    'code' => $code,
  ]);
}

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/world/routes.php';

function capture_world_route(callable $dispatch): BenWorldRouteResponse {
  try {
    $dispatch();
  } catch (BenWorldRouteResponse $response) {
    return $response;
  }
  throw new RuntimeException('World route did not produce a response.');
}

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$input = [
  'business_name' => 'BEN Route Test Cafe',
  'category' => 'Kafe',
  'address' => 'Test Street 1, Istanbul, Türkiye',
  'description' => 'Sponsored map placement route check.',
  'lat' => 41.0082,
  'lng' => 28.9784,
  'image_url' => '',
  'website_url' => '',
  'starts_at' => date('Y-m-d H:i:s', time() - 60),
  'ends_at' => date('Y-m-d H:i:s', time() + 86400),
];

$created = capture_world_route(
  fn() => ben_dispatch_world_routes(
    $pdo,
    'admin/map-ads',
    'POST',
    [],
    $input
  )
);
$id = (int)($created->payload['id'] ?? 0);
if ($created->status !== 200 || $id <= 0 ||
    ($created->payload['status'] ?? null) !== 'draft') {
  throw new RuntimeException('POST admin/map-ads did not create a draft campaign.');
}

$listed = capture_world_route(
  fn() => ben_dispatch_world_routes(
    $pdo,
    'admin/map-ads',
    'GET',
    ['limit' => '100']
  )
);
$items = $listed->payload['items'] ?? [];
if ($listed->status !== 200 || count($items) !== 1 ||
    (int)($items[0]['id'] ?? 0) !== $id) {
  throw new RuntimeException('GET admin/map-ads did not return the created campaign.');
}

$status = capture_world_route(
  fn() => ben_dispatch_world_routes(
    $pdo,
    'admin/map-ads/' . $id . '/status',
    'POST',
    [],
    ['status' => 'active']
  )
);
if ($status->status !== 200 || ($status->payload['updated'] ?? false) !== true) {
  throw new RuntimeException('POST admin/map-ads/{id}/status did not update the campaign.');
}

$GLOBALS['ben_world_test_admin'] = false;
$forbidden = capture_world_route(
  fn() => ben_dispatch_world_routes(
    $pdo,
    'admin/map-ads',
    'GET',
    ['limit' => '100']
  )
);
if ($forbidden->status !== 403 ||
    ($forbidden->payload['code'] ?? '') !== 'ADMIN_REQUIRED') {
  throw new RuntimeException('Non-admin account accessed admin/map-ads.');
}

echo "BEN World admin map-ad GET, POST, status and authorization routes are wired.\n";
