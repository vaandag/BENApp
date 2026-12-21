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

function ben_optional_user_id(PDO $pdo): int {
  return 0;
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

$featuredInput = [
  'title' => 'BEN Featured Place',
  'kind' => 'featured_place',
  'category' => 'Kültür',
  'address' => 'Beyoğlu, İstanbul, Türkiye',
  'description' => 'Admin-managed map point.',
  'lat' => 41.0256,
  'lng' => 28.9741,
  'image_url' => '',
  'action_label' => '',
  'action_url' => '',
  'starts_at' => gmdate('c', time() - 60),
  'ends_at' => gmdate('c', time() + 86400),
];

$featuredCreated = capture_world_route(
  fn() => ben_dispatch_world_routes(
    $pdo,
    'admin/map/featured-places',
    'POST',
    [],
    $featuredInput
  )
);
$featuredId = (int)($featuredCreated->payload['id'] ?? 0);
if ($featuredCreated->status !== 200 || $featuredId <= 0 ||
    ($featuredCreated->payload['status'] ?? null) !== 'draft') {
  throw new RuntimeException('POST admin/map/featured-places did not create a draft.');
}

$featuredListed = capture_world_route(
  fn() => ben_dispatch_world_routes(
    $pdo,
    'admin/map/featured-places',
    'GET',
    ['limit' => '100']
  )
);
$featuredItems = $featuredListed->payload['items'] ?? [];
if ($featuredListed->status !== 200 || count($featuredItems) !== 1 ||
    (int)($featuredItems[0]['id'] ?? 0) !== $featuredId) {
  throw new RuntimeException('GET admin/map/featured-places did not return the draft.');
}

$featuredStatus = capture_world_route(
  fn() => ben_dispatch_world_routes(
    $pdo,
    'admin/map/featured-places/' . $featuredId . '/status',
    'POST',
    [],
    ['status' => 'active']
  )
);
if ($featuredStatus->status !== 200 ||
    ($featuredStatus->payload['updated'] ?? false) !== true) {
  throw new RuntimeException('Featured place status route did not activate the point.');
}

$publicFeatured = capture_world_route(
  fn() => ben_dispatch_world_routes(
    $pdo,
    'map/featured-places',
    'GET',
    ['south' => 40.9, 'west' => 28.8, 'north' => 41.2, 'east' => 29.1]
  )
);
$publicFeaturedItems = $publicFeatured->payload['items'] ?? [];
if ($publicFeatured->status !== 200 ||
    count($publicFeaturedItems) !== 1 ||
    ($publicFeaturedItems[0]['title'] ?? '') !== 'BEN Featured Place') {
  throw new RuntimeException('Public map/featured-places did not return its active point.');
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

$featuredForbidden = capture_world_route(
  fn() => ben_dispatch_world_routes(
    $pdo,
    'admin/map/featured-places',
    'GET',
    ['limit' => '100']
  )
);
if ($featuredForbidden->status !== 403 ||
    ($featuredForbidden->payload['code'] ?? '') !== 'ADMIN_REQUIRED') {
  throw new RuntimeException('Non-admin account accessed admin featured places.');
}

echo "BEN World admin map-ad and featured-place routes enforce admin access and public viewport rules.\n";
