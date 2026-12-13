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

/**
 * Build the Nominatim place-search request context.
 *
 * Keep real CRLF delimiters in HTTP headers. A literal backslash-r/backslash-n
 * makes the header invalid and causes the provider request to fail.
 */
function ben_world_place_search_http_context() {
  return stream_context_create([
    'http' => [
      'timeout' => 5,
      'header' => "User-Agent: BENApp/1.0 (map place search)\r\nAccept: application/json\r\n",
    ],
  ]);
}

/**
 * Search named places with the public Nominatim service.
 * External provider calls are globally rate-limited; callers should debounce
 * user input and request only after an explicit submit.
 *
 * @return array<int, array{name: string, display_name: string, lat: float, lng: float, category: string}>
 */
function ben_world_search_places(
  PDO $pdo,
  string $query,
  int $limit = 8,
  ?callable $geocoder = null,
  ?callable $rateLimiter = null
): array {
  $cleanQuery = trim((string)preg_replace('/[\\x00-\\x1F\\x7F]+/u', ' ', $query));
  $cleanQuery = trim((string)preg_replace('/\\s+/u', ' ', $cleanQuery));
  $length = function_exists('mb_strlen')
    ? mb_strlen($cleanQuery, 'UTF-8')
    : strlen($cleanQuery);
  if ($length < 3 || $length > 100) {
    throw new DomainException('Yer araması 3-100 karakter arasında olmalı.', 422);
  }
  if ($limit < 1 || $limit > 8) {
    throw new DomainException('Yer araması sonuç sayısı geçersiz.', 422);
  }

  if ($rateLimiter !== null) {
    $rateLimiter($pdo, 'world-nominatim-global', 1, 1);
  } elseif ($geocoder === null && function_exists('ben_enforce_rate_limit')) {
    ben_enforce_rate_limit($pdo, 'world-nominatim-global', 1, 1);
  }

  if ($geocoder !== null) {
    $results = $geocoder($cleanQuery, $limit);
  } else {
    $url = 'https://nominatim.openstreetmap.org/search?format=jsonv2&addressdetails=1&limit=' .
      $limit . '&q=' . rawurlencode($cleanQuery);
    $context = ben_world_place_search_http_context();
    $raw = @file_get_contents($url, false, $context);
    if (!is_string($raw) || $raw === '') {
      throw new RuntimeException('Yer arama sağlayıcısına şu anda ulaşılamıyor.');
    }
    $results = json_decode($raw, true);
  }

  if (!is_array($results)) {
    throw new RuntimeException('Yer arama sağlayıcısından geçersiz yanıt alındı.');
  }

  $places = [];
  foreach ($results as $item) {
    if (!is_array($item)) continue;
    $latitude = is_numeric($item['lat'] ?? null) ? (float)$item['lat'] : null;
    $longitude = is_numeric($item['lon'] ?? null) ? (float)$item['lon'] : null;
    $displayName = trim((string)($item['display_name'] ?? ''));
    if ($latitude === null || $longitude === null ||
        !is_finite($latitude) || !is_finite($longitude) ||
        $latitude < -90 || $latitude > 90 ||
        $longitude < -180 || $longitude > 180 ||
        $displayName === '') {
      continue;
    }

    $name = trim((string)($item['name'] ?? ''));
    if ($name === '') {
      $name = trim(explode(',', $displayName, 2)[0]);
    }
    if ($name === '') continue;
    // Nominatim's addresstype distinguishes city, county, suburb and other
    // administrative scopes more reliably than its generic OSM feature type.
    $category = trim((string)($item['addresstype'] ?? $item['type'] ?? $item['class'] ?? 'place'));
    $place = [
      'name' => $name,
      'display_name' => $displayName,
      'lat' => $latitude,
      'lng' => $longitude,
      'category' => $category !== '' ? $category : 'place',
    ];

    // Nominatim boundingbox order is south, north, west, east. Preserve
    // antimeridian-crossing bounds and omit malformed provider extents.
    $rawBounds = $item['boundingbox'] ?? null;
    if (is_array($rawBounds) && count($rawBounds) >= 4) {
      $south = is_numeric($rawBounds[0]) ? (float)$rawBounds[0] : null;
      $north = is_numeric($rawBounds[1]) ? (float)$rawBounds[1] : null;
      $west = is_numeric($rawBounds[2]) ? (float)$rawBounds[2] : null;
      $east = is_numeric($rawBounds[3]) ? (float)$rawBounds[3] : null;
      if ($south !== null && $north !== null && $west !== null && $east !== null &&
          is_finite($south) && is_finite($north) &&
          is_finite($west) && is_finite($east) &&
          $south >= -90 && $north <= 90 && $south <= $north &&
          $west >= -180 && $west <= 180 &&
          $east >= -180 && $east <= 180) {
        $place['bounds'] = [
          'south' => $south,
          'west' => $west,
          'north' => $north,
          'east' => $east,
        ];
      }
    }

    $places[] = $place;
    if (count($places) >= $limit) break;
  }

  return $places;
}
