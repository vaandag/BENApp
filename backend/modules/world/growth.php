<?php
declare(strict_types=1);

/**
 * BEN World growth surfaces: regional discovery, place bookmarks, public
 * memory collections, daily exploration tasks and privacy-safe product events.
 */

function ben_world_growth_length(string $value): int {
  if (function_exists('mb_strlen')) return mb_strlen($value, 'UTF-8');
  $length = preg_match_all('/./us', $value);
  return $length === false ? strlen($value) : $length;
}

function ben_world_growth_key(string $value): string {
  $ascii = iconv('UTF-8', 'ASCII//TRANSLIT//IGNORE', trim($value));
  if (!is_string($ascii) || $ascii === '') $ascii = trim($value);
  $key = strtolower((string)preg_replace('/[^a-z0-9]+/', '-', $ascii));
  return trim($key, '-');
}

function ben_world_growth_coordinates(array $input): array {
  $lat = $input['lat'] ?? $input['latitude'] ?? null;
  $lng = $input['lng'] ?? $input['longitude'] ?? null;
  if (!is_numeric($lat) || !is_numeric($lng) ||
      !is_finite((float)$lat) || !is_finite((float)$lng) ||
      abs((float)$lat) > 90 || abs((float)$lng) > 180) {
    throw new DomainException('Geçerli harita koordinatları gerekli.', 422);
  }
  return [(float)$lat, (float)$lng];
}

function ben_world_growth_public_collections(PDO $pdo, int $limit = 24): array {
  $limit = max(1, min(50, $limit));
  $query = $pdo->prepare(
    "SELECT c.id,c.name,c.description,c.share_slug,c.created_at,c.updated_at,
      u.username,u.avatar_url,
      (SELECT COUNT(*) FROM memory_collection_items i
       JOIN memories m ON m.id=i.memory_id
       WHERE i.collection_id=c.id AND m.privacy='public'
         AND m.entry_format='post'
         AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)) AS item_count
     FROM memory_collections c
     JOIN users u ON u.id=c.user_id
     WHERE c.is_public=1 AND c.share_slug IS NOT NULL AND c.share_slug<>''
     ORDER BY c.updated_at DESC,c.id DESC LIMIT $limit"
  );
  $query->execute();
  return $query->fetchAll(PDO::FETCH_ASSOC) ?: [];
}

function ben_world_growth_region_feed(PDO $pdo, int $userId, array $query): array {
  [$lat, $lng] = ben_world_growth_coordinates($query);
  $resolved = ben_world_resolve_region($pdo, $lat, $lng);
  $region = trim((string)$resolved['region']);
  $country = strtoupper((string)$resolved['country']);
  $regionKey = ben_world_growth_key($region . '-' . $country);

  if ($userId > 0) {
    $visit = $pdo->prepare(
      "INSERT INTO world_region_visits(user_id,region_key,region_name,country,last_seen_at,visit_count)
       VALUES(?,?,?,?,CURRENT_TIMESTAMP,1)
       ON CONFLICT(user_id,region_key) DO UPDATE SET
         region_name=excluded.region_name,country=excluded.country,
         last_seen_at=CURRENT_TIMESTAMP,
         visit_count=world_region_visits.visit_count+1"
    );
    $visit->execute([$userId, $regionKey, $region, $country]);
  }

  // A modest regional viewport keeps the response useful without exposing
  // passive movement histories or exact device locations.
  $latRadius = 0.045;
  $lngRadius = 0.055;
  $memoriesQuery = $pdo->prepare(
    "SELECT m.id,m.user_id,m.title,m.body,m.lat,m.lng,m.media_type,m.media_url,
      m.post_type,m.created_at,m.tags,u.username,u.avatar_url,
      (SELECT COUNT(*) FROM memory_likes l WHERE l.memory_id=m.id) AS likes_count,
      (SELECT COUNT(*) FROM comments c WHERE c.memory_id=m.id) AS comments_count
     FROM memories m
     JOIN users u ON u.id=m.user_id
     WHERE m.entry_format='post'
       AND m.lat BETWEEN ? AND ? AND m.lng BETWEEN ? AND ?
       AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)
       AND (m.privacy='public' OR m.user_id=? OR
         (m.privacy='followers' AND EXISTS(
           SELECT 1 FROM follows f WHERE f.follower_id=? AND f.following_id=m.user_id
         )))
       AND NOT EXISTS(
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=? AND b.blocked_id=m.user_id)
            OR (b.blocker_id=m.user_id AND b.blocked_id=?)
       )
     ORDER BY m.created_at DESC,m.id DESC LIMIT 30"
  );
  $memoriesQuery->execute([
    max(-90, $lat-$latRadius), min(90, $lat+$latRadius),
    max(-180, $lng-$lngRadius), min(180, $lng+$lngRadius),
    $userId, $userId, $userId, $userId,
  ]);
  $memories = $memoriesQuery->fetchAll(PDO::FETCH_ASSOC) ?: [];

  $eventsQuery = $pdo->prepare(
    "SELECT e.id,e.organizer_id,e.title,e.description,e.category,e.location_name,
      e.latitude,e.longitude,e.starts_at,e.ends_at,e.capacity,e.created_at,u.username,
      (SELECT COUNT(*) FROM world_event_attendees a WHERE a.event_id=e.id AND a.status='going') AS attendee_count
     FROM world_events e JOIN users u ON u.id=e.organizer_id
     WHERE e.status='active'
       AND e.latitude BETWEEN ? AND ? AND e.longitude BETWEEN ? AND ?
       AND e.ends_at>CURRENT_TIMESTAMP
     ORDER BY e.starts_at ASC,e.id DESC LIMIT 12"
  );
  $eventsQuery->execute([
    max(-90, $lat-$latRadius), min(90, $lat+$latRadius),
    max(-180, $lng-$lngRadius), min(180, $lng+$lngRadius),
  ]);
  $events = $eventsQuery->fetchAll(PDO::FETCH_ASSOC) ?: [];

  $featuredQuery = $pdo->prepare(
    "SELECT id,title,kind,category,address,description,lat,lng,image_url,
      action_label,action_url,starts_at,ends_at
     FROM world_featured_places
     WHERE status='active' AND starts_at<=CURRENT_TIMESTAMP AND ends_at>CURRENT_TIMESTAMP
       AND lat BETWEEN ? AND ? AND lng BETWEEN ? AND ?
     ORDER BY starts_at DESC,id DESC LIMIT 12"
  );
  $featuredQuery->execute([
    max(-90, $lat-$latRadius), min(90, $lat+$latRadius),
    max(-180, $lng-$lngRadius), min(180, $lng+$lngRadius),
  ]);
  $featured = $featuredQuery->fetchAll(PDO::FETCH_ASSOC) ?: [];

  $following = false;
  if ($userId > 0) {
    $follow = $pdo->prepare(
      'SELECT 1 FROM world_region_follows WHERE user_id=? AND region_key=? LIMIT 1'
    );
    $follow->execute([$userId, $regionKey]);
    $following = $follow->fetchColumn() !== false;
  }

  $visitCount = 0;
  if ($userId > 0) {
    $count = $pdo->prepare(
      'SELECT visit_count FROM world_region_visits WHERE user_id=? AND region_key=? LIMIT 1'
    );
    $count->execute([$userId, $regionKey]);
    $visitCount = (int)($count->fetchColumn() ?: 0);
  }

  return [
    'region' => $region,
    'country' => $country,
    'region_key' => $regionKey,
    'lat' => $lat,
    'lng' => $lng,
    'following' => $following,
    'visit_count' => $visitCount,
    'memory_count' => count($memories),
    'memories' => $memories,
    'events' => $events,
    'featured_places' => $featured,
    'public_collections' => ben_world_growth_public_collections($pdo, 12),
  ];
}

function ben_world_growth_place_payload(array $input): array {
  [$lat, $lng] = ben_world_growth_coordinates($input);
  $name = trim((string)($input['name'] ?? ''));
  $displayName = trim((string)($input['display_name'] ?? $input['address'] ?? $name));
  $category = trim((string)($input['category'] ?? 'place'));
  if (ben_world_growth_length($name) < 2 || ben_world_growth_length($name) > 160 ||
      ben_world_growth_length($displayName) > 500 ||
      ben_world_growth_length($category) > 80) {
    throw new DomainException('Mekân adı veya adresi geçersiz.', 422);
  }
  $keyInput = trim((string)($input['place_key'] ?? ''));
  $key = preg_match('/^[a-f0-9]{32,64}$/', $keyInput)
    ? $keyInput
    : hash('sha256', ben_world_growth_key($name) . ':' . number_format($lat, 5, '.', '') . ':' . number_format($lng, 5, '.', ''));
  return [
    'place_key' => $key,
    'name' => $name,
    'display_name' => $displayName,
    'category' => $category !== '' ? $category : 'place',
    'lat' => $lat,
    'lng' => $lng,
  ];
}

function ben_world_growth_place_list(PDO $pdo, int $userId, string $table): array {
  if (!in_array($table, ['world_place_saves','world_place_follows'], true)) {
    throw new InvalidArgumentException('Invalid place list.');
  }
  $statement = $pdo->prepare(
    "SELECT place_key,name,display_name,category,lat,lng,created_at
     FROM $table WHERE user_id=? ORDER BY created_at DESC,id DESC LIMIT 200"
  );
  $statement->execute([$userId]);
  return $statement->fetchAll(PDO::FETCH_ASSOC) ?: [];
}

function ben_world_growth_save_place(PDO $pdo, int $userId, array $input, string $table): void {
  if (!in_array($table, ['world_place_saves','world_place_follows'], true)) {
    throw new InvalidArgumentException('Invalid place table.');
  }
  $place = ben_world_growth_place_payload($input);
  $statement = $pdo->prepare(
    "INSERT INTO $table(user_id,place_key,name,display_name,category,lat,lng)
     VALUES(?,?,?,?,?,?,?)
     ON CONFLICT(user_id,place_key) DO UPDATE SET
       name=excluded.name,display_name=excluded.display_name,
       category=excluded.category,lat=excluded.lat,lng=excluded.lng"
  );
  $statement->execute([
    $userId,$place['place_key'],$place['name'],$place['display_name'],
    $place['category'],$place['lat'],$place['lng'],
  ]);
}

function ben_world_growth_remove_place(PDO $pdo, int $userId, string $table, string $placeKey): void {
  if (!in_array($table, ['world_place_saves','world_place_follows'], true) ||
      !preg_match('/^[a-f0-9]{32,64}$/', $placeKey)) {
    throw new DomainException('Mekân kaydı geçersiz.', 422);
  }
  $pdo->prepare("DELETE FROM $table WHERE user_id=? AND place_key=?")
    ->execute([$userId, $placeKey]);
}

function ben_world_growth_followed_places_feed(PDO $pdo, int $userId, int $limit = 100): array {
  $limit = max(1, min(100, $limit));
  $places = ben_world_growth_place_list($pdo, $userId, 'world_place_follows');
  $items = [];
  $nearby = $pdo->prepare(
    "SELECT m.id,m.user_id,m.title,m.body,m.media_type,m.media_url,
      m.post_type,m.created_at,u.username,u.avatar_url
     FROM memories m
     JOIN users u ON u.id=m.user_id
     WHERE m.entry_format='post' AND m.privacy='public'
       AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)
       AND m.lat BETWEEN ? AND ? AND m.lng BETWEEN ? AND ?
       AND NOT EXISTS(
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=? AND b.blocked_id=m.user_id)
            OR (b.blocker_id=m.user_id AND b.blocked_id=?)
       )
     ORDER BY m.created_at DESC,m.id DESC LIMIT 5"
  );

  foreach (array_slice($places, 0, 100) as $place) {
    $latitude = (float)$place['lat'];
    $longitude = (float)$place['lng'];
    $radius = 0.003;
    $nearby->execute([
      max(-90, $latitude - $radius),
      min(90, $latitude + $radius),
      max(-180, $longitude - $radius),
      min(180, $longitude + $radius),
      $userId,
      $userId,
    ]);
    foreach ($nearby->fetchAll(PDO::FETCH_ASSOC) ?: [] as $memory) {
      $memory['place_key'] = (string)$place['place_key'];
      $memory['place_name'] = (string)$place['name'];
      $items[] = $memory;
      if (count($items) >= $limit) break 2;
    }
  }

  usort($items, static function (array $left, array $right): int {
    $dateOrder = strcmp((string)$right['created_at'], (string)$left['created_at']);
    return $dateOrder !== 0 ? $dateOrder : ((int)$right['id'] <=> (int)$left['id']);
  });
  return $items;
}


/**
 * Notify accounts that follow the place nearest to a newly published public
 * memory. Notifications are deduplicated per recipient/memory and never carry
 * the memory's precise coordinates.
 */
function ben_world_growth_notify_followed_place_memory(PDO $pdo, int $memoryId): int {
  if ($memoryId <= 0) return 0;

  $memoryQuery = $pdo->prepare(
    "SELECT m.id,m.user_id,m.privacy,m.entry_format,m.post_type,m.lat,m.lng,
            m.expires_at,u.username
     FROM memories m
     JOIN users u ON u.id=m.user_id
     WHERE m.id=? LIMIT 1"
  );
  $memoryQuery->execute([$memoryId]);
  $memory = $memoryQuery->fetch(PDO::FETCH_ASSOC);
  if (!is_array($memory) ||
      (string)($memory['privacy'] ?? '') !== 'public' ||
      (string)($memory['entry_format'] ?? '') !== 'post' ||
      !in_array((string)($memory['post_type'] ?? ''), ['memory','story'], true) ||
      $memory['lat'] === null || $memory['lng'] === null ||
      ($memory['expires_at'] !== null &&
       trim((string)$memory['expires_at']) !== '' &&
       strtotime((string)$memory['expires_at']) <= time())) {
    return 0;
  }

  $ownerId = (int)$memory['user_id'];
  $latitude = (float)$memory['lat'];
  $longitude = (float)$memory['lng'];
  if ($ownerId <= 0 || !is_finite($latitude) || !is_finite($longitude) ||
      $latitude < -90 || $latitude > 90 ||
      $longitude < -180 || $longitude > 180) {
    return 0;
  }

  // Match the same ~300 m discovery envelope used by the followed-place feed.
  $radius = 0.003;
  $placeQuery = $pdo->prepare(
    "SELECT f.user_id,f.name,f.lat,f.lng
     FROM world_place_follows f
     WHERE f.user_id<>?
       AND f.lat BETWEEN ? AND ?
       AND f.lng BETWEEN ? AND ?
       AND NOT EXISTS(
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=f.user_id AND b.blocked_id=?)
            OR (b.blocker_id=? AND b.blocked_id=f.user_id)
       )
     ORDER BY f.user_id,f.created_at DESC,f.id DESC"
  );
  $placeQuery->execute([
    $ownerId,
    max(-90, $latitude - $radius),
    min(90, $latitude + $radius),
    max(-180, $longitude - $radius),
    min(180, $longitude + $radius),
    $ownerId,
    $ownerId,
  ]);

  // One account can follow several overlapping places. Keep only its nearest
  // matching place so a single memory creates one notification for that user.
  $recipients = [];
  $longitudeScale = max(0.01, cos(deg2rad($latitude)));
  foreach ($placeQuery->fetchAll(PDO::FETCH_ASSOC) ?: [] as $place) {
    $recipientId = (int)($place['user_id'] ?? 0);
    $placeLat = (float)($place['lat'] ?? 0);
    $placeLng = (float)($place['lng'] ?? 0);
    if ($recipientId <= 0 || $recipientId === $ownerId ||
        !is_finite($placeLat) || !is_finite($placeLng)) {
      continue;
    }
    $latDelta = $placeLat - $latitude;
    $lngDelta = ($placeLng - $longitude) * $longitudeScale;
    $distance = ($latDelta * $latDelta) + ($lngDelta * $lngDelta);
    if (!isset($recipients[$recipientId]) ||
        $distance < $recipients[$recipientId]['distance']) {
      $recipients[$recipientId] = [
        'name' => trim((string)($place['name'] ?? 'takip ettiğin mekân')),
        'distance' => $distance,
      ];
    }
  }

  if ($recipients === []) return 0;

  $ownerName = trim((string)($memory['username'] ?? 'Bir BEN kullanıcısı'));
  if ($ownerName === '') $ownerName = 'Bir BEN kullanıcısı';
  $insert = $pdo->prepare(
    "INSERT OR IGNORE INTO notifications(
       user_id,type,text,target_type,target_id,actor_user_id
     ) VALUES(?,?,?,?,?,?)"
  );
  $created = 0;
  foreach ($recipients as $recipientId => $recipient) {
    $placeName = trim((string)$recipient['name']);
    if ($placeName === '') $placeName = 'takip ettiğin mekân';
    $message = $ownerName . ', takip ettiğin ' . $placeName .
      ' yakınlarında yeni bir herkese açık anı paylaştı.';
    $insert->execute([
      (int)$recipientId,
      'place_memory',
      $message,
      'memory',
      $memoryId,
      $ownerId,
    ]);
    $created += $insert->rowCount() > 0 ? 1 : 0;
  }

  return $created;
}

function ben_world_growth_follow_region(PDO $pdo, int $userId, array $input, bool $follow): void {
  $region = trim((string)($input['region'] ?? ''));
  $country = strtoupper(trim((string)($input['country'] ?? 'TR')));
  if ($region === '' || ben_world_growth_length($region) > 120 ||
      !preg_match('/^[A-Z]{2}$/', $country)) {
    throw new DomainException('Bölge bilgisi geçersiz.', 422);
  }
  $key = ben_world_growth_key($region . '-' . $country);
  if ($follow) {
    $pdo->prepare(
      'INSERT OR IGNORE INTO world_region_follows(user_id,region_key,region_name,country) VALUES(?,?,?,?)'
    )->execute([$userId,$key,$region,$country]);
  } else {
    $pdo->prepare(
      'DELETE FROM world_region_follows WHERE user_id=? AND region_key=?'
    )->execute([$userId,$key]);
  }
}

function ben_world_growth_tasks(PDO $pdo, int $userId): array {
  $today = gmdate('Y-m-d');
  $counts = [];
  $query = $pdo->prepare(
    "SELECT COUNT(*) FROM memories
     WHERE user_id=? AND entry_format='post' AND lat IS NOT NULL AND lng IS NOT NULL
       AND date(created_at)=?"
  );
  $query->execute([$userId,$today]);
  $counts['memory'] = (int)$query->fetchColumn();

  $query = $pdo->prepare(
    'SELECT COUNT(*) FROM world_region_visits WHERE user_id=? AND date(last_seen_at)=?'
  );
  $query->execute([$userId,$today]);
  $counts['regions'] = (int)$query->fetchColumn();

  $query = $pdo->prepare(
    'SELECT COUNT(*) FROM world_place_saves WHERE user_id=? AND date(created_at)=?'
  );
  $query->execute([$userId,$today]);
  $counts['places'] = (int)$query->fetchColumn();

  $query = $pdo->prepare(
    'SELECT COUNT(*) FROM memory_collections WHERE user_id=? AND is_public=1 AND date(updated_at)=?'
  );
  $query->execute([$userId,$today]);
  $counts['collection'] = (int)$query->fetchColumn();

  $definitions = [
    ['key'=>'local_memory','title'=>'Bulunduğun yerde bir anı bırak','description'=>'Güncel konumunla bir anı yayınla.','counter'=>'memory','target'=>1,'xp'=>75],
    ['key'=>'two_regions','title'=>'İki farklı bölgeyi keşfet','description'=>'BEN WORLD üzerinde iki farklı bölge sayfası aç.','counter'=>'regions','target'=>2,'xp'=>50],
    ['key'=>'place_collector','title'=>'İki mekânı kaydet','description'=>'Daha sonra gitmek istediğin iki mekânı kaydet.','counter'=>'places','target'=>2,'xp'=>40],
    ['key'=>'public_curator','title'=>'Bir koleksiyonu paylaş','description'=>'Bir anı koleksiyonunu herkese açık yap.','counter'=>'collection','target'=>1,'xp'=>75],
  ];

  $tasks = [];
  foreach ($definitions as $definition) {
    $progress = min($definition['target'], (int)$counts[$definition['counter']]);
    $completed = $progress >= $definition['target'];
    $completion = $pdo->prepare(
      'SELECT 1 FROM world_discovery_task_completions WHERE user_id=? AND task_key=? AND task_date=?'
    );
    $completion->execute([$userId,$definition['key'],$today]);
    $claimed = $completion->fetchColumn() !== false;
    if ($completed && !$claimed) {
      $pdo->prepare(
        'INSERT OR IGNORE INTO world_discovery_task_completions(user_id,task_key,task_date,xp_awarded) VALUES(?,?,?,?)'
      )->execute([$userId,$definition['key'],$today,$definition['xp']]);
      $claimed = true;
    }
    $tasks[] = $definition + [
      'progress'=>$progress,
      'completed'=>$completed,
      'claimed'=>$claimed,
      'today'=>$today,
    ];
  }
  return ['tasks'=>$tasks,'today'=>$today];
}

function ben_world_growth_track_event(PDO $pdo, int $userId, array $input): void {
  $allowed = [
    'app_open','map_open','region_open','region_follow','memory_open',
    'memory_publish','profile_follow','place_save','place_follow',
    'collection_public','collection_open','task_complete','event_rsvp',
    'discovery_search','share_click','notification_open',
  ];
  $name = trim((string)($input['event_name'] ?? ''));
  if (!in_array($name, $allowed, true)) {
    throw new DomainException('Ölçüm olayı desteklenmiyor.', 422);
  }
  $sessionId = trim((string)($input['session_id'] ?? ''));
  if ($sessionId !== '' && !preg_match('/^[A-Za-z0-9._:-]{8,80}$/', $sessionId)) {
    throw new DomainException('Oturum ölçüm anahtarı geçersiz.', 422);
  }
  $platform = strtolower(trim((string)($input['platform'] ?? 'unknown')));
  if (!in_array($platform, ['android','ios','web','unknown'], true)) $platform = 'unknown';
  $properties = $input['properties'] ?? [];
  if (!is_array($properties)) $properties = [];
  // Only retain small, non-identifying product context.
  $safe = [];
  foreach (['surface','source','category','region','result_count','item_type'] as $key) {
    if (!array_key_exists($key, $properties)) continue;
    $value = $properties[$key];
    if (is_scalar($value)) {
      $string = trim((string)$value);
      if (ben_world_growth_length($string) <= 80) $safe[$key] = $string;
    }
  }
  $pdo->prepare(
    'INSERT INTO ben_product_analytics(user_id,event_name,session_id,platform,properties_json) VALUES(?,?,?,?,?)'
  )->execute([
    $userId > 0 ? $userId : null,
    $name,
    $sessionId !== '' ? $sessionId : null,
    $platform,
    json_encode($safe, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES),
  ]);
}

function ben_world_growth_metrics(PDO $pdo, int $days): array {
  $days = max(1,min(90,$days));
  $summary = $pdo->prepare(
    "SELECT COUNT(*) AS events,
      COUNT(DISTINCT user_id) AS active_users,
      COUNT(DISTINCT CASE WHEN event_name='app_open' THEN user_id END) AS app_open_users
     FROM ben_product_analytics WHERE created_at>=datetime('now',?)"
  );
  $summary->execute(['-' . $days . ' days']);
  $counts = $summary->fetch(PDO::FETCH_ASSOC) ?: [];
  $top = $pdo->prepare(
    "SELECT event_name,COUNT(*) AS total,COUNT(DISTINCT user_id) AS users
     FROM ben_product_analytics WHERE created_at>=datetime('now',?)
     GROUP BY event_name ORDER BY total DESC,event_name ASC LIMIT 20"
  );
  $top->execute(['-' . $days . ' days']);
  $funnel = $pdo->prepare(
    "SELECT
      COUNT(DISTINCT CASE WHEN event_name='app_open' THEN user_id END) AS opened,
      COUNT(DISTINCT CASE WHEN event_name='map_open' THEN user_id END) AS map_opened,
      COUNT(DISTINCT CASE WHEN event_name='region_open' THEN user_id END) AS region_opened,
      COUNT(DISTINCT CASE WHEN event_name='place_save' THEN user_id END) AS saved_place,
      COUNT(DISTINCT CASE WHEN event_name='memory_publish' THEN user_id END) AS published_memory
     FROM ben_product_analytics WHERE created_at>=datetime('now',?)"
  );
  $funnel->execute(['-' . $days . ' days']);

  $retention = [];
  foreach ([1, 7, 30] as $offsetDays) {
    $cohort = $pdo->prepare(
      "SELECT
        COUNT(*) AS cohort_users,
        SUM(CASE WHEN EXISTS(
          SELECT 1 FROM ben_product_analytics returned
          WHERE returned.user_id=cohort.user_id
            AND returned.event_name='app_open'
            AND returned.created_at>=datetime(cohort.first_seen, ?)
            AND returned.created_at<datetime(cohort.first_seen, ?)
        ) THEN 1 ELSE 0 END) AS returned_users
       FROM (
         SELECT user_id,MIN(created_at) AS first_seen
         FROM ben_product_analytics
         WHERE event_name='app_open' AND user_id IS NOT NULL
         GROUP BY user_id
       ) cohort
       WHERE cohort.first_seen>=datetime('now','-90 days')
         AND cohort.first_seen<datetime('now',?)"
    );
    $cohort->execute([
      '+' . $offsetDays . ' days',
      '+' . ($offsetDays + 1) . ' days',
      '-' . $offsetDays . ' days',
    ]);
    $row = $cohort->fetch(PDO::FETCH_ASSOC) ?: [];
    $cohortUsers = (int)($row['cohort_users'] ?? 0);
    $returnedUsers = (int)($row['returned_users'] ?? 0);
    $retention['d' . $offsetDays] = [
      'cohort_users' => $cohortUsers,
      'returned_users' => $returnedUsers,
      'rate' => $cohortUsers > 0 ? round($returnedUsers / $cohortUsers, 4) : 0.0,
    ];
  }

  return [
    'days'=>$days,
    'summary'=>$counts,
    'events'=>$top->fetchAll(PDO::FETCH_ASSOC) ?: [],
    'funnel'=>$funnel->fetch(PDO::FETCH_ASSOC) ?: [],
    'retention'=>$retention,
  ];
}

function ben_dispatch_world_growth_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $query,
  array $input = []
): void {
  if ($path === 'regions/feed' && $method === 'GET') {
    $userId = ben_optional_user_id($pdo);
    try {
      [$lat,$lng] = ben_world_growth_coordinates($query);
      ben_enforce_rate_limit($pdo,'world-region-feed-ip:' . hash('sha256',(string)($_SERVER['REMOTE_ADDR'] ?? 'unknown')),90,60);
      if ($userId > 0) ben_enforce_rate_limit($pdo,'world-region-feed-user:' . $userId,60,60);
      ben_json(['ok'=>true] + ben_world_growth_region_feed($pdo,$userId,$query));
    } catch (DomainException $error) {
      ben_error($error->getMessage(),(int)$error->getCode() ?: 422,'INVALID_REGION_FEED');
    }
  }

  if ($path === 'regions/following' && $method === 'GET') {
    $userId = ben_require_user_id($pdo);
    $items = $pdo->prepare(
      'SELECT region_key,region_name,country,created_at FROM world_region_follows WHERE user_id=? ORDER BY created_at DESC LIMIT 200'
    );
    $items->execute([$userId]);
    ben_json(['ok'=>true,'items'=>$items->fetchAll(PDO::FETCH_ASSOC) ?: []]);
  }

  if (($path === 'regions/follow' || $path === 'regions/unfollow') && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    try {
      ben_world_growth_follow_region($pdo,$userId,$input,$path === 'regions/follow');
      ben_json(['ok'=>true,'following'=>$path === 'regions/follow']);
    } catch (DomainException $error) {
      ben_error($error->getMessage(),(int)$error->getCode() ?: 422,'INVALID_REGION_FOLLOW');
    }
  }

  if ($path === 'places/followed/feed' && $method === 'GET') {
    $userId = ben_require_user_id($pdo);
    ben_json([
      'ok' => true,
      'items' => ben_world_growth_followed_places_feed(
        $pdo,
        $userId,
        (int)($query['limit'] ?? 100)
      ),
    ]);
  }

  if ($path === 'places/saved' && $method === 'GET') {
    $userId = ben_require_user_id($pdo);
    ben_json(['ok'=>true,'items'=>ben_world_growth_place_list($pdo,$userId,'world_place_saves')]);
  }
  if ($path === 'places/followed' && $method === 'GET') {
    $userId = ben_require_user_id($pdo);
    ben_json(['ok'=>true,'items'=>ben_world_growth_place_list($pdo,$userId,'world_place_follows')]);
  }
  if (($path === 'places/save' || $path === 'places/follow') && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    try {
      $table = $path === 'places/save' ? 'world_place_saves' : 'world_place_follows';
      ben_world_growth_save_place($pdo,$userId,$input,$table);
      ben_json(['ok'=>true,'place_key'=>ben_world_growth_place_payload($input)['place_key']]);
    } catch (DomainException $error) {
      ben_error($error->getMessage(),(int)$error->getCode() ?: 422,'INVALID_PLACE_ACTION');
    }
  }
  if (preg_match('#^places/(saved|followed)/([a-f0-9]{32,64})$#',$path,$match) && $method === 'DELETE') {
    $userId = ben_require_user_id($pdo);
    $table = $match[1] === 'saved' ? 'world_place_saves' : 'world_place_follows';
    ben_world_growth_remove_place($pdo,$userId,$table,$match[2]);
    ben_json(['ok'=>true,'removed'=>true]);
  }

  if ($path === 'collections/visibility' && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    $collectionId = filter_var($input['collection_id'] ?? null,FILTER_VALIDATE_INT);
    $public = filter_var($input['is_public'] ?? null,FILTER_VALIDATE_BOOLEAN,FILTER_NULL_ON_FAILURE);
    if (!$collectionId || $collectionId < 1 || $public === null) {
      ben_error('Koleksiyon paylaşım bilgisi geçersiz.',422,'INVALID_COLLECTION_VISIBILITY');
    }
    $lookup = $pdo->prepare('SELECT id FROM memory_collections WHERE id=? AND user_id=? LIMIT 1');
    $lookup->execute([$collectionId,$userId]);
    if ($lookup->fetchColumn() === false) ben_error('Koleksiyon bulunamadı.',404,'COLLECTION_NOT_FOUND');
    $slug = null;
    if ($public) {
      $current = $pdo->prepare('SELECT share_slug FROM memory_collections WHERE id=?');
      $current->execute([$collectionId]);
      $slug = $current->fetchColumn();
      if (!is_string($slug) || $slug === '') $slug = bin2hex(random_bytes(12));
    }
    $pdo->prepare(
      'UPDATE memory_collections SET is_public=?,share_slug=?,updated_at=CURRENT_TIMESTAMP WHERE id=? AND user_id=?'
    )->execute([$public ? 1 : 0,$slug,$collectionId,$userId]);
    ben_json(['ok'=>true,'is_public'=>$public,'share_slug'=>$slug]);
  }

  if ($path === 'collections/public' && $method === 'GET') {
    ben_json(['ok'=>true,'items'=>ben_world_growth_public_collections($pdo,(int)($query['limit'] ?? 24))]);
  }
  if (preg_match('#^collections/share/([a-f0-9]{24})$#',$path,$match) && $method === 'GET') {
    $statement = $pdo->prepare(
      "SELECT c.id,c.name,c.description,c.share_slug,c.created_at,c.updated_at,
        u.username,u.avatar_url,
        (SELECT COUNT(*) FROM memory_collection_items i
         JOIN memories m ON m.id=i.memory_id
         WHERE i.collection_id=c.id AND m.privacy='public' AND m.entry_format='post'
           AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)) AS item_count
       FROM memory_collections c JOIN users u ON u.id=c.user_id
       WHERE c.is_public=1 AND c.share_slug=? LIMIT 1"
    );
    $statement->execute([$match[1]]);
    $collection = $statement->fetch(PDO::FETCH_ASSOC);
    if (!is_array($collection)) ben_error('Paylaşılan koleksiyon bulunamadı.',404,'COLLECTION_NOT_FOUND');
    $items = $pdo->prepare(
      "SELECT m.id,m.user_id,m.title,m.body,m.lat,m.lng,m.media_type,m.media_url,
        m.post_type,m.created_at,m.tags,u.username,u.avatar_url
       FROM memory_collection_items i
       JOIN memories m ON m.id=i.memory_id
       JOIN users u ON u.id=m.user_id
       WHERE i.collection_id=? AND m.privacy='public' AND m.entry_format='post'
         AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)
       ORDER BY i.created_at DESC,m.id DESC LIMIT 100"
    );
    $items->execute([(int)$collection['id']]);
    ben_json(['ok'=>true,'collection'=>$collection,'items'=>$items->fetchAll(PDO::FETCH_ASSOC) ?: []]);
  }

  if ($path === 'discovery/tasks' && $method === 'GET') {
    $userId = ben_require_user_id($pdo);
    ben_json(['ok'=>true] + ben_world_growth_tasks($pdo,$userId));
  }

  if ($path === 'analytics/events' && $method === 'POST') {
    $userId = ben_optional_user_id($pdo);
    $remoteAddress = trim((string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    ben_enforce_rate_limit(
      $pdo,
      'analytics-event-ip:' . hash('sha256', $remoteAddress !== '' ? $remoteAddress : 'unknown'),
      240,
      60
    );
    if ($userId > 0) {
      ben_enforce_rate_limit($pdo, 'analytics-event-user:' . $userId, 120, 60);
    }
    try {
      ben_world_growth_track_event($pdo,$userId,$input);
      ben_json(['ok'=>true]);
    } catch (DomainException $error) {
      ben_error($error->getMessage(),(int)$error->getCode() ?: 422,'INVALID_ANALYTICS_EVENT');
    }
  }

  if ($path === 'admin/analytics/summary' && $method === 'GET') {
    $userId = ben_require_user_id($pdo);
    if (!ben_is_admin_user($userId)) ben_error('Yönetici yetkisi gerekli.',403,'ADMIN_REQUIRED');
    ben_enforce_rate_limit($pdo,'admin-analytics:' . $userId,30,3600);
    ben_json(['ok'=>true] + ben_world_growth_metrics($pdo,(int)($query['days'] ?? 30)));
  }
}
