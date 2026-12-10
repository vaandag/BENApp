<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/world/region_service.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$calls = [];
$geocoder = static function (string $query, int $limit) use (&$calls): array {
  $calls[] = [$query, $limit];
  return [
    [
      'name' => 'Galata Kulesi',
      'display_name' => 'Galata Kulesi, Beyoğlu, İstanbul, Türkiye',
      'lat' => '41.0256',
      'lon' => '28.9741',
      'type' => 'attraction',
    ],
    [
      'display_name' => 'Sahil Parkı, İstanbul, Türkiye',
      'lat' => '41.02',
      'lon' => '29.01',
      'class' => 'leisure',
    ],
    [
      'display_name' => 'Invalid coordinate',
      'lat' => 'not-a-number',
      'lon' => '29',
    ],
    [
      'display_name' => 'Missing display',
      'lat' => '41',
      'lon' => '29',
    ],
  ];
};
$rateCalls = [];
$rateLimiter = static function (
  PDO $database,
  string $bucket,
  int $limit,
  int $windowSeconds
) use (&$rateCalls): void {
  $rateCalls[] = [$bucket, $limit, $windowSeconds];
};

$places = ben_world_search_places(
  $pdo,
  "  Galata\x01 Kulesi  ",
  8,
  $geocoder,
  $rateLimiter
);
if (count($places) !== 2 ||
    $places[0]['name'] !== 'Galata Kulesi' ||
    $places[0]['lat'] !== 41.0256 ||
    $places[1]['name'] !== 'Sahil Parkı' ||
    $places[1]['category'] !== 'leisure' ||
    $calls !== [['Galata Kulesi', 8]] ||
    $rateCalls !== [['world-nominatim-global', 1, 1]]) {
  throw new RuntimeException('World place search mismatch: ' . var_export([
    'places' => $places,
    'calls' => $calls,
    'rate_calls' => $rateCalls,
  ], true));
}

$invalidRejected = false;
try {
  ben_world_search_places($pdo, 'ab', 8, $geocoder, $rateLimiter);
} catch (DomainException $error) {
  $invalidRejected = (int)$error->getCode() === 422;
}
if (!$invalidRejected) {
  throw new RuntimeException('World place search accepted a too-short query.');
}

$limitRejected = false;
try {
  ben_world_search_places($pdo, 'Istanbul', 9, $geocoder, $rateLimiter);
} catch (DomainException $error) {
  $limitRejected = (int)$error->getCode() === 422;
}
if (!$limitRejected) {
  throw new RuntimeException('World place search accepted an excessive result limit.');
}

echo "World place search normalizes results, validates input and rate-limits provider usage.\n";
