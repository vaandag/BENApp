<?php
declare(strict_types=1);

/**
 * Validate geographic coordinates supplied to World API endpoints.
 *
 * @return array{0: float, 1: float}
 */
function ben_world_coordinates_from_query(array $query): array {
  if (!array_key_exists('lat', $query) ||
      !array_key_exists('lng', $query) ||
      !is_numeric($query['lat']) ||
      !is_numeric($query['lng'])) {
    throw new DomainException('Geçerli enlem ve boylam gerekli.', 422);
  }

  $latitude = (float)$query['lat'];
  $longitude = (float)$query['lng'];
  if (!is_finite($latitude) || !is_finite($longitude) ||
      $latitude < -90 || $latitude > 90 ||
      $longitude < -180 || $longitude > 180) {
    throw new DomainException('Geçersiz konum.', 422);
  }

  return [$latitude, $longitude];
}

/**
 * Reverse geocode one coordinate through Nominatim.
 * The caller is responsible for cache lookup and persistence.
 */
function ben_world_reverse_geocode(float $latitude, float $longitude): ?array {
  $url = 'https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=' .
    rawurlencode((string)$latitude) . '&lon=' .
    rawurlencode((string)$longitude) . '&zoom=10&addressdetails=1';
  $context = stream_context_create([
    'http' => [
      'timeout' => 3,
      'header' => "User-Agent: BENApp/1.0\r\nAccept: application/json\r\n",
    ],
  ]);

  $raw = @file_get_contents($url, false, $context);
  if (!is_string($raw) || $raw === '') return null;
  $decoded = json_decode($raw, true);
  return is_array($decoded) ? $decoded : null;
}

/**
 * Resolve city/region labels and cache successful lookups for 30 days.
 *
 * Cache granularity is 0.01 degrees (roughly neighborhood scale); it avoids
 * sending repeated reverse-geocoding requests while users pan around one area.
 *
 * @return array{region: string, country: string}
 */
function ben_world_resolve_region(
  PDO $pdo,
  float $latitude,
  float $longitude,
  ?callable $geocoder = null,
  ?callable $rateLimiter = null
): array {
  if (!is_finite($latitude) || !is_finite($longitude) ||
      $latitude < -90 || $latitude > 90 ||
      $longitude < -180 || $longitude > 180) {
    throw new DomainException('Geçersiz konum.', 422);
  }

  $latitudeBucket = (int)round($latitude * 100);
  $longitudeBucket = (int)round($longitude * 100);
  $cached = $pdo->prepare(
    "SELECT region, country FROM world_region_cache
     WHERE lat_bucket=? AND lng_bucket=?
       AND updated_at >= datetime('now','-30 days')
     LIMIT 1"
  );
  $cached->execute([$latitudeBucket, $longitudeBucket]);
  $row = $cached->fetch(PDO::FETCH_ASSOC);
  if (is_array($row)) {
    return [
      'region' => (string)$row['region'],
      'country' => strtoupper((string)$row['country']),
    ];
  }

  if ($rateLimiter !== null) {
    $rateLimiter($pdo, 'world-nominatim-global', 1, 1);
  } elseif ($geocoder === null && function_exists('ben_enforce_rate_limit')) {
    // Shared server-wide provider guard: cached coordinates never consume it.
    ben_enforce_rate_limit($pdo, 'world-nominatim-global', 1, 1);
  }

  $geo = $geocoder !== null
    ? $geocoder($latitude, $longitude)
    : ben_world_reverse_geocode($latitude, $longitude);
  $address = is_array($geo) && is_array($geo['address'] ?? null)
    ? $geo['address'] : [];

  $region = '';
  foreach (['city', 'town', 'municipality', 'county', 'state'] as $key) {
    $candidate = trim((string)($address[$key] ?? ''));
    if ($candidate !== '') {
      $region = $candidate;
      break;
    }
  }
  $country = strtoupper(trim((string)($address['country_code'] ?? 'TR')));
  if (!preg_match('/^[A-Z]{2}$/', $country)) $country = 'TR';
  $resolvedRegion = $region !== '' ? $region : 'Bölgesel BEN';

  // Cache only an actual geocoder address response. A temporary outage must
  // not poison the cache with the generic fallback label.
  if ($address !== []) {
    $store = $pdo->prepare(
      'INSERT OR REPLACE INTO world_region_cache
       (lat_bucket, lng_bucket, region, country, updated_at)
       VALUES(?,?,?,?,CURRENT_TIMESTAMP)'
    );
    $store->execute([
      $latitudeBucket,
      $longitudeBucket,
      $resolvedRegion,
      $country,
    ]);
  }

  return ['region' => $resolvedRegion, 'country' => $country];
}

/**
 * Resolve and idempotently create the persistent regional chat room.
 *
 * @return array{id: int, slug: string, name: string, country: string}
 */
function ben_world_get_or_create_regional_room(
  PDO $pdo,
  float $latitude,
  float $longitude,
  ?callable $geocoder = null,
  ?callable $rateLimiter = null
): array {
  $resolved = ben_world_resolve_region(
    $pdo,
    $latitude,
    $longitude,
    $geocoder,
    $rateLimiter
  );
  $region = $resolved['region'];
  $country = $resolved['country'];
  $transliterated = iconv('UTF-8', 'ASCII//TRANSLIT//IGNORE', $country . '-' . $region);
  if (!is_string($transliterated) || $transliterated === '') {
    $transliterated = $country . '-regional-ben';
  }
  $slug = strtolower(trim((string)preg_replace('/[^a-z0-9]+/i', '-', $transliterated), '-'));
  if ($slug === '') $slug = strtolower($country) . '-regional-ben';

  $insert = $pdo->prepare(
    'INSERT OR IGNORE INTO regional_rooms(slug,name,country) VALUES(?,?,?)'
  );
  $insert->execute([$slug, $region, $country]);

  $select = $pdo->prepare(
    'SELECT id, slug, name, country FROM regional_rooms WHERE slug=? LIMIT 1'
  );
  $select->execute([$slug]);
  $room = $select->fetch(PDO::FETCH_ASSOC);
  if (!is_array($room)) {
    throw new RuntimeException('Bölgesel BEN odası oluşturulamadı.');
  }

  return [
    'id' => (int)$room['id'],
    'slug' => (string)$room['slug'],
    'name' => (string)$room['name'],
    'country' => (string)$room['country'],
  ];
}
