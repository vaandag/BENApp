<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/world/region_service.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$geocoderCalls = 0;
$geocoder = static function (float $latitude, float $longitude) use (&$geocoderCalls): array {
  $geocoderCalls++;
  return [
    'address' => [
      'city' => 'Beylikduzu',
      'country_code' => 'tr',
    ],
  ];
};

$first = ben_world_resolve_region($pdo, 41.001, 28.601, $geocoder);
$nearby = ben_world_resolve_region($pdo, 41.002, 28.602, $geocoder);
if ($first !== ['region' => 'Beylikduzu', 'country' => 'TR'] ||
    $nearby !== $first ||
    $geocoderCalls !== 1) {
  throw new RuntimeException('World region lookup did not reuse the coordinate-bucket cache.');
}

$roomA = ben_world_get_or_create_regional_room($pdo, 41.001, 28.601, $geocoder);
$roomB = ben_world_get_or_create_regional_room($pdo, 41.002, 28.602, $geocoder);
if ($roomA['id'] <= 0 || $roomA !== $roomB ||
    $roomA['name'] !== 'Beylikduzu' || $roomA['country'] !== 'TR') {
  throw new RuntimeException('World regional room was not created idempotently.');
}

$cacheCount = (int)$pdo->query('SELECT COUNT(*) FROM world_region_cache')->fetchColumn();
$roomCount = (int)$pdo->query('SELECT COUNT(*) FROM regional_rooms')->fetchColumn();
if ($cacheCount !== 1 || $roomCount !== 1 || $geocoderCalls !== 1) {
  throw new RuntimeException('World region cache or room records were duplicated.');
}

$rateLimitCalls = [];
$rateLimiter = static function (
  PDO $database,
  string $bucket,
  int $limit,
  int $windowSeconds
) use (&$rateLimitCalls): void {
  $rateLimitCalls[] = [$bucket, $limit, $windowSeconds];
};
$limitedA = ben_world_resolve_region(
  $pdo,
  42.001,
  29.001,
  $geocoder,
  $rateLimiter
);
$limitedB = ben_world_resolve_region(
  $pdo,
  42.002,
  29.002,
  $geocoder,
  $rateLimiter
);
if ($limitedA !== $limitedB || count($rateLimitCalls) !== 1 ||
    $rateLimitCalls[0] !== ['world-nominatim-global', 1, 1]) {
  throw new RuntimeException('World geocoder rate limit did not run on cache miss or was repeated on cache hit.');
}

$fallbackCalls = 0;
$fallbackGeocoder = static function () use (&$fallbackCalls): ?array {
  $fallbackCalls++;
  return null;
};
$fallbackA = ben_world_resolve_region($pdo, 39.001, 32.001, $fallbackGeocoder);
$fallbackB = ben_world_resolve_region($pdo, 39.001, 32.001, $fallbackGeocoder);
if ($fallbackA['region'] !== 'Bölgesel BEN' ||
    $fallbackB !== $fallbackA ||
    $fallbackCalls !== 2) {
  throw new RuntimeException('World fallback result was cached after a failed geocoder request.');
}

$invalidRejected = false;
try {
  ben_world_resolve_region($pdo, 91, 181, $geocoder);
} catch (DomainException $error) {
  $invalidRejected = (int)$error->getCode() === 422;
}
if (!$invalidRejected) {
  throw new RuntimeException('World service accepted invalid geographic coordinates.');
}

$missingRejected = false;
try {
  ben_world_coordinates_from_query(['lat' => 41.0]);
} catch (DomainException $error) {
  $missingRejected = (int)$error->getCode() === 422;
}
if (!$missingRejected) {
  throw new RuntimeException('World route coordinate parser accepted a missing longitude.');
}

echo "World region resolution caches geocoding and creates regional rooms idempotently.\n";
