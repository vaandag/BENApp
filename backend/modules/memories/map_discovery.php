<?php
declare(strict_types=1);

/**
 * Validate the current map viewport. west > east is a valid antimeridian
 * crossing and is handled as two longitude ranges by the SQL query.
 *
 * @return array{south: float, west: float, north: float, east: float}
 */
function ben_memory_map_bounds_from_query(array $query): array {
  $values = [];
  foreach (['south', 'west', 'north', 'east'] as $key) {
    if (!array_key_exists($key, $query) || !is_numeric($query[$key])) {
      throw new DomainException('Harita alanı için dört geçerli koordinat gerekli.', 422);
    }
    $values[$key] = (float)$query[$key];
  }

  if (!is_finite($values['south']) ||
      !is_finite($values['west']) ||
      !is_finite($values['north']) ||
      !is_finite($values['east']) ||
      $values['south'] < -90 || $values['north'] > 90 ||
      $values['south'] > $values['north'] ||
      $values['west'] < -180 || $values['west'] > 180 ||
      $values['east'] < -180 || $values['east'] > 180) {
    throw new DomainException('Harita alanı koordinatları geçersiz.', 422);
  }

  return $values;
}

/**
 * Return only memories the viewer is authorized to discover inside a map
 * viewport. The count is computed over the full viewport, independent of the
 * current cursor page. No user-location or live-presence data is returned.
 *
 * @return array{items: array, total_count: int, next_cursor: int, has_more: bool}
 */
function ben_memory_map_discover(
  PDO $pdo,
  int $viewerId,
  array $query
): array {
  if ($viewerId < 0) {
    throw new InvalidArgumentException('Harita görüntüleyici kimliği geçersiz.');
  }

  $bounds = ben_memory_map_bounds_from_query($query);
  $limitValue = $query['limit'] ?? 100;
  if (!is_numeric($limitValue)) {
    throw new DomainException('Harita sayfa boyutu geçersiz.', 422);
  }
  $limit = max(1, min(100, (int)$limitValue));

  $beforeId = 0;
  if (array_key_exists('before_id', $query) && $query['before_id'] !== '') {
    if (!is_numeric($query['before_id']) || (int)$query['before_id'] < 1) {
      throw new DomainException('Harita sayfa imleci geçersiz.', 422);
    }
    $beforeId = (int)$query['before_id'];
  }

  $postType = trim((string)($query['post_type'] ?? 'all'));
  if (!in_array($postType, ['all', 'story', 'memory'], true)) {
    throw new DomainException('Harita anı filtresi geçersiz.', 422);
  }
  $mediaType = trim((string)($query['media_type'] ?? 'all'));
  if (!in_array($mediaType, ['all', 'photo', 'video', 'music', 'location', 'text'], true)) {
    throw new DomainException('Harita içerik türü filtresi geçersiz.', 422);
  }

  $conditions = [
    '(m.expires_at IS NULL OR m.expires_at > CURRENT_TIMESTAMP)',
    "m.entry_format = 'post'",
    'm.lat IS NOT NULL',
    'm.lng IS NOT NULL',
    'm.lat BETWEEN -90 AND 90',
    'm.lng BETWEEN -180 AND 180',
    'NOT EXISTS (
      SELECT 1 FROM user_blocks b
      WHERE (b.blocker_id = ? AND b.blocked_id = m.user_id)
         OR (b.blocker_id = m.user_id AND b.blocked_id = ?)
    )',
    "(m.privacy = 'public' OR m.user_id = ? OR
      (m.privacy = 'followers' AND EXISTS (
        SELECT 1 FROM follows f
        WHERE f.follower_id = ? AND f.following_id = m.user_id
      )))",
    'm.lat BETWEEN ? AND ?',
  ];
  $params = [
    $viewerId,
    $viewerId,
    $viewerId,
    $viewerId,
    $bounds['south'],
    $bounds['north'],
  ];

  if ($bounds['west'] <= $bounds['east']) {
    $conditions[] = 'm.lng BETWEEN ? AND ?';
    $params[] = $bounds['west'];
    $params[] = $bounds['east'];
  } else {
    // A viewport crossing +180/-180 consists of the two outer longitude bands.
    $conditions[] = '(m.lng >= ? OR m.lng <= ?)';
    $params[] = $bounds['west'];
    $params[] = $bounds['east'];
  }

  if ($postType !== 'all') {
    $conditions[] = 'm.post_type = ?';
    $params[] = $postType;
  }
  if ($mediaType !== 'all') {
    $conditions[] = 'm.media_type = ?';
    $params[] = $mediaType;
  }

  $whereSql = implode(' AND ', $conditions);
  $countStatement = $pdo->prepare(
    "SELECT COUNT(*) FROM memories m WHERE $whereSql"
  );
  $countStatement->execute($params);
  $totalCount = (int)$countStatement->fetchColumn();

  $pageConditions = $conditions;
  $pageParams = $params;
  if ($beforeId > 0) {
    $pageConditions[] = 'm.id < ?';
    $pageParams[] = $beforeId;
  }
  $pageWhereSql = implode(' AND ', $pageConditions);

  $statement = $pdo->prepare(
    "SELECT m.*,
       u.username AS username,
       u.avatar_url AS avatar_url,
       (SELECT COUNT(*) FROM memory_likes l
        WHERE l.memory_id = m.id AND l.user_id = ?) AS liked,
       (SELECT COUNT(*) FROM memory_saves s
        WHERE s.memory_id = m.id AND s.user_id = ?) AS saved,
       (SELECT COUNT(*) FROM memory_likes l
        WHERE l.memory_id = m.id) AS likes_count,
       (SELECT COUNT(*) FROM memory_saves s
        WHERE s.memory_id = m.id) AS saves_count,
       (SELECT COUNT(*) FROM comments c
        WHERE c.memory_id = m.id) AS comments_count
     FROM memories m
     LEFT JOIN users u ON u.id = m.user_id
     WHERE $pageWhereSql
     ORDER BY m.id DESC
     LIMIT " . ($limit + 1)
  );
  $statement->execute(array_merge([$viewerId, $viewerId], $pageParams));
  $rows = $statement->fetchAll(PDO::FETCH_ASSOC);

  $hasMore = count($rows) > $limit;
  if ($hasMore) {
    array_pop($rows);
  }

  $nextCursor = $beforeId;
  if ($rows !== []) {
    $nextCursor = (int)$rows[count($rows) - 1]['id'];
  }

  foreach ($rows as &$row) {
    $row['liked'] = (bool)$row['liked'];
    $row['saved'] = (bool)$row['saved'];
    $row['likes_count'] = (int)$row['likes_count'];
    $row['saves_count'] = (int)$row['saves_count'];
    $row['comments_count'] = (int)$row['comments_count'];
  }
  unset($row);

  return [
    'items' => $rows,
    'total_count' => $totalCount,
    'next_cursor' => $nextCursor,
    'has_more' => $hasMore,
  ];
}

/**
 * Aggregate authorized memories into geographic density cells for low-zoom
 * BEN World exploration. The response contains memory counts only: no user
 * or live-presence coordinates are exposed.
 *
 * @return array{cells: array, total_count: int}
 */
function ben_memory_map_density(PDO $pdo, int $viewerId, array $query): array {
  if ($viewerId < 0) {
    throw new InvalidArgumentException('Harita görüntüleyici kimliği geçersiz.');
  }

  $bounds = ben_memory_map_bounds_from_query($query);
  $cellValue = $query['cell_size'] ?? 0.05;
  if (!is_numeric($cellValue) || !is_finite((float)$cellValue)) {
    throw new DomainException('Yoğunluk hücresi geçersiz.', 422);
  }
  $cellSize = (float)$cellValue;
  if ($cellSize < 0.001 || $cellSize > 1.0) {
    throw new DomainException('Yoğunluk hücresi 0.001-1.0 derece arasında olmalı.', 422);
  }

  $limitValue = $query['limit'] ?? 240;
  if (!is_numeric($limitValue)) {
    throw new DomainException('Yoğunluk sonucu sayısı geçersiz.', 422);
  }
  $limit = max(1, min(300, (int)$limitValue));

  $postType = trim((string)($query['post_type'] ?? 'all'));
  if (!in_array($postType, ['all', 'story', 'memory'], true)) {
    throw new DomainException('Harita anı filtresi geçersiz.', 422);
  }
  $mediaType = trim((string)($query['media_type'] ?? 'all'));
  if (!in_array($mediaType, ['all', 'photo', 'video', 'music', 'location', 'text'], true)) {
    throw new DomainException('Harita içerik türü filtresi geçersiz.', 422);
  }

  $conditions = [
    '(m.expires_at IS NULL OR m.expires_at > CURRENT_TIMESTAMP)',
    "m.entry_format = 'post'",
    'm.lat IS NOT NULL',
    'm.lng IS NOT NULL',
    'm.lat BETWEEN -90 AND 90',
    'm.lng BETWEEN -180 AND 180',
    'NOT EXISTS (
      SELECT 1 FROM user_blocks b
      WHERE (b.blocker_id = ? AND b.blocked_id = m.user_id)
         OR (b.blocker_id = m.user_id AND b.blocked_id = ?)
    )',
    "(m.privacy = 'public' OR m.user_id = ? OR
      (m.privacy = 'followers' AND EXISTS (
        SELECT 1 FROM follows f
        WHERE f.follower_id = ? AND f.following_id = m.user_id
      )))",
    'm.lat BETWEEN ? AND ?',
  ];
  $params = [
    $viewerId,
    $viewerId,
    $viewerId,
    $viewerId,
    $bounds['south'],
    $bounds['north'],
  ];

  if ($bounds['west'] <= $bounds['east']) {
    $conditions[] = 'm.lng BETWEEN ? AND ?';
    $params[] = $bounds['west'];
    $params[] = $bounds['east'];
  } else {
    $conditions[] = '(m.lng >= ? OR m.lng <= ?)';
    $params[] = $bounds['west'];
    $params[] = $bounds['east'];
  }

  if ($postType !== 'all') {
    $conditions[] = 'm.post_type = ?';
    $params[] = $postType;
  }
  if ($mediaType !== 'all') {
    $conditions[] = 'm.media_type = ?';
    $params[] = $mediaType;
  }

  $whereSql = implode(' AND ', $conditions);
  $countStatement = $pdo->prepare(
    "SELECT COUNT(*) FROM memories m WHERE $whereSql"
  );
  $countStatement->execute($params);
  $totalCount = (int)$countStatement->fetchColumn();

  // Coarsen the grid if sparse points would exceed the response cell cap.
  // Without this step, SQL LIMIT silently hides low-density locations.
  $effectiveCellSize = $cellSize;
  $groupCount = $totalCount;
  for ($attempt = 0; $attempt < 64 && $groupCount > $limit; $attempt++) {
    $grid = number_format($effectiveCellSize, 6, '.', '');
    $groupCountStatement = $pdo->prepare(
      "SELECT COUNT(*) FROM (
         SELECT 1 FROM memories m
         WHERE $whereSql
         GROUP BY
           CAST(ROUND(m.lat / $grid, 0) AS INTEGER),
           CAST(ROUND(m.lng / $grid, 0) AS INTEGER)
       ) AS density_groups"
    );
    $groupCountStatement->execute($params);
    $groupCount = (int)$groupCountStatement->fetchColumn();
    if ($groupCount <= $limit) break;

    $scale = max(1.5, sqrt($groupCount / $limit) * 1.08);
    $effectiveCellSize = min(720.0, $effectiveCellSize * $scale);
  }

  // A 720-degree grid maps every valid coordinate into a single cell.
  $grid = number_format($effectiveCellSize, 6, '.', '');
  $statement = $pdo->prepare(
    "SELECT AVG(m.lat) AS lat, AVG(m.lng) AS lng, COUNT(*) AS memory_count
     FROM memories m
     WHERE $whereSql
     GROUP BY
       CAST(ROUND(m.lat / $grid, 0) AS INTEGER),
       CAST(ROUND(m.lng / $grid, 0) AS INTEGER)
     ORDER BY memory_count DESC
     LIMIT $limit"
  );
  $statement->execute($params);
  $cells = [];
  foreach ($statement->fetchAll(PDO::FETCH_ASSOC) as $row) {
    $cells[] = [
      'lat' => (float)$row['lat'],
      'lng' => (float)$row['lng'],
      'count' => (int)$row['memory_count'],
    ];
  }

  return [
    'cells' => $cells,
    'total_count' => $totalCount,
    'cell_size' => $effectiveCellSize,
  ];
}
