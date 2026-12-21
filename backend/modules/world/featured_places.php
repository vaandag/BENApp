<?php
declare(strict_types=1);

/**
 * BEN World curated places and editorial map points.
 * Only administrators can create or change campaign status. Public discovery
 * is limited to active, in-date points intersecting the requested viewport.
 */

function ben_world_featured_place_validate(array $input): array {
  $title = trim((string)($input['title'] ?? ''));
  $kind = trim((string)($input['kind'] ?? 'featured_place'));
  $category = trim((string)($input['category'] ?? ''));
  $address = trim((string)($input['address'] ?? ''));
  $description = trim((string)($input['description'] ?? ''));
  $lat = $input['lat'] ?? null;
  $lng = $input['lng'] ?? null;
  $imageUrl = trim((string)($input['image_url'] ?? ''));
  $actionLabel = trim((string)($input['action_label'] ?? ''));
  $actionUrl = trim((string)($input['action_url'] ?? ''));
  $startsAt = trim((string)($input['starts_at'] ?? ''));
  $endsAt = trim((string)($input['ends_at'] ?? ''));

  $allowedKinds = ['featured_place', 'public_point', 'event_zone', 'editorial'];
  if ($title === '' || strlen($title) > 120 ||
      !in_array($kind, $allowedKinds, true) ||
      $category === '' || strlen($category) > 60 ||
      $address === '' || strlen($address) > 300 ||
      strlen($description) > 700 ||
      strlen($actionLabel) > 48) {
    throw new DomainException('Mekân adı, geçerli tür, kategori ve adres gerekli; açıklama en fazla 700 karakter olabilir.', 422);
  }

  if (!is_numeric($lat) || !is_numeric($lng) ||
      !is_finite((float)$lat) || !is_finite((float)$lng) ||
      (float)$lat < -90 || (float)$lat > 90 ||
      (float)$lng < -180 || (float)$lng > 180) {
    throw new DomainException('Geçerli mekân koordinatları gerekli.', 422);
  }

  foreach (['Görsel' => $imageUrl, 'Aksiyon bağlantısı' => $actionUrl] as $label => $url) {
    if ($url !== '' && (strlen($url) > 500 ||
        filter_var($url, FILTER_VALIDATE_URL) === false ||
        strtolower((string)parse_url($url, PHP_URL_SCHEME)) !== 'https')) {
      throw new DomainException($label . ' adresi HTTPS olmalı.', 422);
    }
  }

  $startDate = $startsAt === ''
    ? new DateTimeImmutable('now', new DateTimeZone('UTC'))
    : ben_world_map_ad_utc_datetime($startsAt);
  $endDate = ben_world_map_ad_utc_datetime($endsAt);
  if ($startDate === null || $endDate === null || $endDate <= $startDate) {
    throw new DomainException('Geçerli başlangıç ve bitiş tarihleri gerekli; bitiş başlangıçtan sonra olmalı.', 422);
  }

  return [
    'title' => $title,
    'kind' => $kind,
    'category' => $category,
    'address' => $address,
    'description' => $description,
    'lat' => (float)$lat,
    'lng' => (float)$lng,
    'image_url' => $imageUrl,
    'action_label' => $actionLabel,
    'action_url' => $actionUrl,
    'starts_at' => $startDate->format('Y-m-d H:i:s'),
    'ends_at' => $endDate->format('Y-m-d H:i:s'),
  ];
}

function ben_world_admin_featured_places(PDO $pdo, int $limit = 100): array {
  $limit = max(1, min(200, $limit));
  return $pdo->query(
    'SELECT id,title,kind,category,address,description,lat,lng,image_url,
            action_label,action_url,starts_at,ends_at,status,created_at
     FROM world_featured_places ORDER BY id DESC LIMIT ' . $limit
  )->fetchAll(PDO::FETCH_ASSOC);
}

function ben_world_admin_create_featured_place(PDO $pdo, int $adminId, array $input): int {
  $place = ben_world_featured_place_validate($input);
  $statement = $pdo->prepare(
    "INSERT INTO world_featured_places
     (title,kind,category,address,description,lat,lng,image_url,action_label,
      action_url,starts_at,ends_at,status,created_by)
     VALUES(?,?,?,?,?,?,?,?,?,?,?,?,'draft',?)"
  );
  $statement->execute([
    $place['title'], $place['kind'], $place['category'], $place['address'],
    $place['description'], $place['lat'], $place['lng'], $place['image_url'],
    $place['action_label'], $place['action_url'], $place['starts_at'],
    $place['ends_at'], $adminId,
  ]);
  return (int)$pdo->lastInsertId();
}

function ben_world_admin_set_featured_place_status(
  PDO $pdo,
  int $placeId,
  string $status
): void {
  if ($placeId <= 0 || !in_array($status, ['draft', 'active', 'paused', 'ended'], true)) {
    throw new DomainException('Öne çıkarılmış mekân durumu geçersiz.', 422);
  }
  $statement = $pdo->prepare(
    'UPDATE world_featured_places SET status=?,updated_at=CURRENT_TIMESTAMP WHERE id=?'
  );
  $statement->execute([$status, $placeId]);
  if ($statement->rowCount() === 0) {
    $check = $pdo->prepare('SELECT 1 FROM world_featured_places WHERE id=?');
    $check->execute([$placeId]);
    if (!$check->fetchColumn()) {
      throw new DomainException('Öne çıkarılmış mekân bulunamadı.', 404);
    }
  }
}

function ben_world_map_featured_places(PDO $pdo, array $query): array {
  foreach (['south', 'west', 'north', 'east'] as $key) {
    if (!isset($query[$key]) || !is_numeric($query[$key]) ||
        !is_finite((float)$query[$key])) {
      throw new DomainException('Harita alanı koordinatları gerekli.', 422);
    }
  }

  $south = (float)$query['south'];
  $west = (float)$query['west'];
  $north = (float)$query['north'];
  $east = (float)$query['east'];
  if ($south < -90 || $north > 90 || $south > $north ||
      $west < -180 || $west > 180 || $east < -180 || $east > 180) {
    throw new DomainException('Harita alanı koordinatları geçersiz.', 422);
  }

  $where = 'status=? AND starts_at<=CURRENT_TIMESTAMP AND ends_at>CURRENT_TIMESTAMP AND lat BETWEEN ? AND ?';
  $params = ['active', $south, $north];
  if ($west <= $east) {
    $where .= ' AND lng BETWEEN ? AND ?';
    array_push($params, $west, $east);
  } else {
    $where .= ' AND (lng>=? OR lng<=?)';
    array_push($params, $west, $east);
  }

  $limit = max(1, min(100, (int)($query['limit'] ?? 60)));
  $statement = $pdo->prepare(
    "SELECT id,title,kind,category,address,description,lat,lng,image_url,
            action_label,action_url,ends_at
     FROM world_featured_places WHERE $where ORDER BY id DESC LIMIT $limit"
  );
  $statement->execute($params);
  $items = $statement->fetchAll(PDO::FETCH_ASSOC);
  foreach ($items as &$item) {
    $item['id'] = (int)$item['id'];
    $item['lat'] = (float)$item['lat'];
    $item['lng'] = (float)$item['lng'];
    $item['is_featured_place'] = true;
  }
  unset($item);
  return $items;
}
