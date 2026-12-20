<?php
declare(strict_types=1);

/**
 * BEN World sponsored map campaigns. Only administrators can create or
 * activate campaigns; public map discovery returns active, in-date campaigns.
 */
/**
 * BEN map-ad campaign timestamps are stored and compared as UTC.
 * Timestamp strings with an explicit offset are converted to UTC; strings
 * without one are treated as UTC rather than inheriting the server timezone.
 */
function ben_world_map_ad_utc_datetime(string $value): ?DateTimeImmutable {
  $value = trim($value);
  if ($value === '') return null;
  try {
    return (new DateTimeImmutable($value, new DateTimeZone('UTC')))
      ->setTimezone(new DateTimeZone('UTC'));
  } catch (Throwable $error) {
    return null;
  }
}

function ben_world_map_ad_validate(array $input): array {
  $name = trim((string)($input['business_name'] ?? ''));
  $category = trim((string)($input['category'] ?? ''));
  $address = trim((string)($input['address'] ?? ''));
  $description = trim((string)($input['description'] ?? ''));
  $lat = $input['lat'] ?? null;
  $lng = $input['lng'] ?? null;
  $imageUrl = trim((string)($input['image_url'] ?? ''));
  $websiteUrl = trim((string)($input['website_url'] ?? ''));
  $startsAt = trim((string)($input['starts_at'] ?? ''));
  $endsAt = trim((string)($input['ends_at'] ?? ''));

  if ($name === '' || strlen($name) > 120 ||
      $category === '' || strlen($category) > 60 ||
      $address === '' || strlen($address) > 300 ||
      $description === '' || strlen($description) > 500) {
    throw new DomainException('İşletme, kategori, adres ve 500 karakteri aşmayan tanıtım metni gerekli.', 422);
  }
  if (!is_numeric($lat) || !is_numeric($lng) ||
      !is_finite((float)$lat) || !is_finite((float)$lng) ||
      (float)$lat < -90 || (float)$lat > 90 ||
      (float)$lng < -180 || (float)$lng > 180) {
    throw new DomainException('Geçerli işletme koordinatları gerekli.', 422);
  }
  foreach (['Görsel' => $imageUrl, 'Web sitesi' => $websiteUrl] as $label => $url) {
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
  $start = $startDate->format('Y-m-d H:i:s');
  return [
    'business_name' => $name,
    'category' => $category,
    'address' => $address,
    'description' => $description,
    'lat' => (float)$lat,
    'lng' => (float)$lng,
    'image_url' => $imageUrl,
    'website_url' => $websiteUrl,
    'starts_at' => $start,
    'ends_at' => $endDate->format('Y-m-d H:i:s'),
  ];
}

function ben_world_admin_map_ads(PDO $pdo, int $limit = 100): array {
  $limit = max(1, min(200, $limit));
  return $pdo->query(
    "SELECT id,business_name,category,address,description,lat,lng,image_url,
            website_url,starts_at,ends_at,status,created_at
     FROM map_ad_campaigns ORDER BY id DESC LIMIT " . $limit
  )->fetchAll(PDO::FETCH_ASSOC);
}

function ben_world_admin_create_map_ad(PDO $pdo, int $adminId, array $input): int {
  $campaign = ben_world_map_ad_validate($input);
  $statement = $pdo->prepare(
    "INSERT INTO map_ad_campaigns
     (business_name,category,address,description,lat,lng,image_url,website_url,
      starts_at,ends_at,status,created_by)
     VALUES(?,?,?,?,?,?,?,?,?,?,'draft',?)"
  );
  $statement->execute([
    $campaign['business_name'], $campaign['category'], $campaign['address'],
    $campaign['description'], $campaign['lat'], $campaign['lng'],
    $campaign['image_url'], $campaign['website_url'], $campaign['starts_at'],
    $campaign['ends_at'], $adminId,
  ]);
  return (int)$pdo->lastInsertId();
}

function ben_world_admin_set_map_ad_status(PDO $pdo, int $campaignId, string $status): void {
  if ($campaignId <= 0 || !in_array($status, ['draft','active','paused','ended'], true)) {
    throw new DomainException('Reklam durumu geçersiz.', 422);
  }
  $statement = $pdo->prepare(
    'UPDATE map_ad_campaigns SET status=?,updated_at=CURRENT_TIMESTAMP WHERE id=?'
  );
  $statement->execute([$status, $campaignId]);
  if ($statement->rowCount() === 0) {
    $check = $pdo->prepare('SELECT 1 FROM map_ad_campaigns WHERE id=?');
    $check->execute([$campaignId]);
    if (!$check->fetchColumn()) throw new DomainException('Reklam kampanyası bulunamadı.', 404);
  }
}

function ben_world_map_ads(PDO $pdo, array $query): array {
  foreach (['south','west','north','east'] as $key) {
    if (!isset($query[$key]) || !is_numeric($query[$key]) || !is_finite((float)$query[$key])) {
      throw new DomainException('Harita alanı koordinatları gerekli.', 422);
    }
  }
  $south=(float)$query['south']; $west=(float)$query['west'];
  $north=(float)$query['north']; $east=(float)$query['east'];
  if ($south < -90 || $north > 90 || $south > $north ||
      $west < -180 || $west > 180 || $east < -180 || $east > 180) {
    throw new DomainException('Harita alanı koordinatları geçersiz.', 422);
  }
  $where = 'status=? AND starts_at<=CURRENT_TIMESTAMP AND ends_at>CURRENT_TIMESTAMP AND lat BETWEEN ? AND ?';
  $params = ['active',$south,$north];
  if ($west <= $east) {
    $where .= ' AND lng BETWEEN ? AND ?';
    array_push($params,$west,$east);
  } else {
    $where .= ' AND (lng>=? OR lng<=?)';
    array_push($params,$west,$east);
  }
  $limit=max(1,min(100,(int)($query['limit']??60)));
  $statement=$pdo->prepare(
    "SELECT id,business_name,category,address,description,lat,lng,image_url,
            website_url,ends_at
     FROM map_ad_campaigns WHERE $where ORDER BY id DESC LIMIT $limit"
  );
  $statement->execute($params);
  $items=$statement->fetchAll(PDO::FETCH_ASSOC);
  foreach($items as &$item) {
    $item['id']=(int)$item['id'];
    $item['lat']=(float)$item['lat'];
    $item['lng']=(float)$item['lng'];
    $item['is_sponsored']=true;
  }
  unset($item);
  return $items;
}
