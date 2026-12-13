<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/world/region_service.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

// Guard the real HTTP header separators used by the live Nominatim request.
// This prevents literal "\\r\\n" characters from silently breaking search.
$searchHttpOptions = stream_context_get_options(
  ben_world_place_search_http_context()
);
$searchHeader = (string)($searchHttpOptions['http']['header'] ?? '');
if (!str_contains($searchHeader, "Accept: application/json\r\n") ||
    str_contains($searchHeader, '\\r\\n')) {
  throw new RuntimeException('World place search must use real CRLF HTTP header delimiters.');
}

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
      'name' => 'Kadıköy',
      'display_name' => 'Kadıköy, İstanbul, Türkiye',
      'lat' => '40.98',
      'lon' => '29.05',
      'type' => 'administrative',
      'class' => 'boundary',
      'addresstype' => 'suburb',
      'boundingbox' => ['40.95', '41.03', '29.01', '29.10'],
    ],
    [
      'display_name' => 'Invalid coordinate',
      'lat' => 'not-a-number',
      'lon' => '29',
    ],
    [
      'display_name' => '',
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
if (count($places) !== 3 ||
    $places[0]['name'] !== 'Galata Kulesi' ||
    $places[0]['lat'] !== 41.0256 ||
    $places[1]['name'] !== 'Sahil Parkı' ||
    $places[1]['category'] !== 'leisure' ||
    $places[2]['name'] !== 'Kadıköy' ||
    $places[2]['category'] !== 'suburb' ||
    $places[2]['bounds'] !== [
      'south' => 40.95,
      'west' => 29.01,
      'north' => 41.03,
      'east' => 29.10,
    ] ||
    $calls !== [['Galata Kulesi', 8]] ||
    $rateCalls !== [['world-nominatim-global', 1, 1]]) {
  throw new RuntimeException('World place search did not normalize provider results or apply its global provider limit.');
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
