<?php
declare(strict_types=1);

require_once __DIR__ . '/../trust/content_filter.php';

/**
 * BEN Clan Activities: location-aware gatherings and shared member missions.
 * Progress is derived from unique server-side contributions, never a client
 * supplied counter. Coordinates are optional for missions and required for
 * physical events so the map can project them in a later World-map slice.
 */

function ben_clan_activity_length(string $value): int {
  $length = preg_match_all('/./us', $value);
  return $length === false ? strlen($value) : $length;
}

/** @return array{0:float,1:float}|null */
function ben_clan_activity_coordinates(
  mixed $latitude,
  mixed $longitude,
  bool $required = false
): ?array {
  $hasLatitude = $latitude !== null && $latitude !== '';
  $hasLongitude = $longitude !== null && $longitude !== '';
  if (!$hasLatitude && !$hasLongitude) {
    if ($required) throw new DomainException('Etkinlik için harita konumu gerekli.', 422);
    return null;
  }
  if (!$hasLatitude || !$hasLongitude || !is_numeric($latitude) || !is_numeric($longitude)) {
    throw new DomainException('Enlem ve boylam birlikte girilmeli.', 422);
  }
  $lat = (float)$latitude;
  $lng = (float)$longitude;
  if (!is_finite($lat) || !is_finite($lng) || $lat < -90 || $lat > 90 || $lng < -180 || $lng > 180) {
    throw new DomainException('Harita koordinatları geçersiz.', 422);
  }
  return [$lat, $lng];
}

function ben_clan_activity_datetime(mixed $value, string $label): string {
  if (!is_string($value) || trim($value) === '') {
    throw new DomainException($label . ' tarihi gerekli.', 422);
  }
  try {
    $date = new DateTimeImmutable($value);
  } catch (Throwable) {
    throw new DomainException($label . ' tarihi geçersiz.', 422);
  }
  return $date->setTimezone(new DateTimeZone('UTC'))->format('Y-m-d H:i:s');
}

function ben_clan_activity_assert_member(PDO $pdo, int $clanId, int $userId): array {
  $membership = ben_clan_membership($pdo, $clanId, $userId);
  if ($clanId <= 0 || $userId <= 0 || $membership === null || $membership['status'] !== 'active') {
    throw new DomainException('Bu işlem için aktif klan üyeliği gerekli.', 403);
  }
  return $membership;
}

function ben_clan_activity_assert_manager(PDO $pdo, int $clanId, int $userId): array {
  $membership = ben_clan_activity_assert_member($pdo, $clanId, $userId);
  if (!in_array($membership['role'], ['owner', 'admin'], true)) {
    throw new DomainException('Bu işlem için klan yöneticisi olmalısın.', 403);
  }
  return $membership;
}

function ben_clan_activity_distance_m(float $lat1, float $lng1, float $lat2, float $lng2): float {
  $earthRadius = 6371000.0;
  $latDelta = deg2rad($lat2 - $lat1);
  $lngDelta = deg2rad($lng2 - $lng1);
  $a = sin($latDelta / 2) ** 2
    + cos(deg2rad($lat1)) * cos(deg2rad($lat2)) * sin($lngDelta / 2) ** 2;
  return 2 * $earthRadius * atan2(sqrt($a), sqrt(max(0.0, 1 - $a)));
}

/** @return list<array<string,mixed>> */
function ben_clan_event_list(PDO $pdo, int $clanId, int $viewerId): array {
  ben_clan_activity_assert_member($pdo, $clanId, $viewerId);
  $statement = $pdo->prepare(
    "SELECT e.id,e.clan_id,e.created_by,e.title,e.description,e.location_name,
            e.latitude,e.longitude,e.starts_at,e.ends_at,e.capacity,e.status,e.created_at,
            u.username AS creator_username,u.avatar_url AS creator_avatar_url,
            (SELECT COUNT(*) FROM clan_event_attendees a
             WHERE a.event_id=e.id AND a.status IN ('going','attended')) AS going_count,
            (SELECT COUNT(*) FROM clan_event_attendees a
             WHERE a.event_id=e.id AND a.status='attended') AS attended_count,
            (SELECT a.status FROM clan_event_attendees a
             WHERE a.event_id=e.id AND a.user_id=?) AS viewer_status
     FROM clan_events e JOIN users u ON u.id=e.created_by
     WHERE e.clan_id=? AND e.status='active'
     ORDER BY CASE WHEN e.starts_at>=CURRENT_TIMESTAMP THEN 0 ELSE 1 END,
              e.starts_at ASC,e.id DESC LIMIT 60"
  );
  $statement->execute([$viewerId, $clanId]);
  $events = $statement->fetchAll(PDO::FETCH_ASSOC);
  foreach ($events as &$event) {
    foreach (['id','clan_id','created_by','going_count','attended_count'] as $key) {
      $event[$key] = (int)$event[$key];
    }
    $event['capacity'] = $event['capacity'] === null ? null : (int)$event['capacity'];
    $event['latitude'] = $event['latitude'] === null ? null : (float)$event['latitude'];
    $event['longitude'] = $event['longitude'] === null ? null : (float)$event['longitude'];
    $attendees = $pdo->prepare(
      "SELECT a.user_id,a.status,u.username,u.avatar_url
       FROM clan_event_attendees a JOIN users u ON u.id=a.user_id
       WHERE a.event_id=? AND a.status IN ('going','attended')
       ORDER BY CASE a.status WHEN 'attended' THEN 0 ELSE 1 END,a.updated_at ASC
       LIMIT 40"
    );
    $attendees->execute([$event['id']]);
    $event['attendees'] = array_map(
      static function (array $row): array {
        $row['user_id'] = (int)$row['user_id'];
        return $row;
      },
      $attendees->fetchAll(PDO::FETCH_ASSOC)
    );
  }
  unset($event);
  return $events;
}

/** @return list<array<string,mixed>> */
function ben_clan_mission_list(PDO $pdo, int $clanId, int $viewerId): array {
  ben_clan_activity_assert_member($pdo, $clanId, $viewerId);
  $pdo->prepare(
    "UPDATE clan_missions SET status='expired',updated_at=CURRENT_TIMESTAMP
     WHERE clan_id=? AND status='active' AND ends_at<CURRENT_TIMESTAMP"
  )->execute([$clanId]);
  $statement = $pdo->prepare(
    "SELECT m.id,m.clan_id,m.created_by,m.title,m.description,m.target_count,
            m.location_name,m.latitude,m.longitude,m.ends_at,m.status,m.created_at,
            u.username AS creator_username,
            (SELECT COUNT(*) FROM clan_mission_contributions c
             WHERE c.mission_id=m.id) AS progress_count,
            EXISTS(SELECT 1 FROM clan_mission_contributions c
                   WHERE c.mission_id=m.id AND c.user_id=?) AS viewer_contributed
     FROM clan_missions m JOIN users u ON u.id=m.created_by
     WHERE m.clan_id=? AND m.status IN ('active','completed','expired')
     ORDER BY CASE m.status WHEN 'active' THEN 0 WHEN 'completed' THEN 1 ELSE 2 END,
              m.ends_at ASC,m.id DESC LIMIT 60"
  );
  $statement->execute([$viewerId, $clanId]);
  $missions = $statement->fetchAll(PDO::FETCH_ASSOC);
  foreach ($missions as &$mission) {
    foreach (['id','clan_id','created_by','target_count','progress_count'] as $key) {
      $mission[$key] = (int)$mission[$key];
    }
    $mission['viewer_contributed'] = (bool)$mission['viewer_contributed'];
    $mission['latitude'] = $mission['latitude'] === null ? null : (float)$mission['latitude'];
    $mission['longitude'] = $mission['longitude'] === null ? null : (float)$mission['longitude'];
    $contributors = $pdo->prepare(
      'SELECT c.user_id,u.username,u.avatar_url,c.created_at
       FROM clan_mission_contributions c JOIN users u ON u.id=c.user_id
       WHERE c.mission_id=? ORDER BY c.created_at ASC LIMIT 30'
    );
    $contributors->execute([$mission['id']]);
    $mission['contributors'] = array_map(
      static function (array $row): array {
        $row['user_id'] = (int)$row['user_id'];
        return $row;
      },
      $contributors->fetchAll(PDO::FETCH_ASSOC)
    );
  }
  unset($mission);
  return $missions;
}

function ben_clan_create_event(PDO $pdo, int $clanId, int $userId, array $input): int {
  ben_clan_activity_assert_member($pdo, $clanId, $userId);
  $title = trim((string)($input['title'] ?? ''));
  $description = trim((string)($input['description'] ?? ''));
  $locationName = trim((string)($input['location_name'] ?? ''));
  ben_trust_moderation_check_text($title, 'clan event title');
  ben_trust_moderation_check_text($description, 'clan event description');
  ben_trust_moderation_check_text($locationName, 'clan event location');
  if (ben_clan_activity_length($title) < 3 || ben_clan_activity_length($title) > 70) {
    throw new DomainException('Etkinlik adı 3-70 karakter arasında olmalı.', 422);
  }
  if (ben_clan_activity_length($description) > 500) {
    throw new DomainException('Etkinlik açıklaması en fazla 500 karakter olmalı.', 422);
  }
  if (ben_clan_activity_length($locationName) < 2 || ben_clan_activity_length($locationName) > 140) {
    throw new DomainException('Buluşma yeri 2-140 karakter arasında olmalı.', 422);
  }
  $coordinates = ben_clan_activity_coordinates($input['latitude'] ?? null, $input['longitude'] ?? null, true);
  $startsAt = ben_clan_activity_datetime($input['starts_at'] ?? null, 'Başlangıç');
  $endsAt = ben_clan_activity_datetime($input['ends_at'] ?? null, 'Bitiş');
  $now = new DateTimeImmutable('now', new DateTimeZone('UTC'));
  $start = new DateTimeImmutable($startsAt, new DateTimeZone('UTC'));
  $end = new DateTimeImmutable($endsAt, new DateTimeZone('UTC'));
  if ($start <= $now || $start > $now->modify('+180 days') || $end <= $start || $end > $start->modify('+72 hours')) {
    throw new DomainException('Etkinlik 180 gün içinde başlamalı ve 72 saatten uzun sürmemeli.', 422);
  }
  $capacity = null;
  if (isset($input['capacity']) && $input['capacity'] !== '') {
    if (!is_numeric($input['capacity'])) throw new DomainException('Katılımcı sınırı geçersiz.', 422);
    $capacity = (int)$input['capacity'];
    if ($capacity < 2 || $capacity > 500) throw new DomainException('Katılımcı sınırı 2-500 arasında olmalı.', 422);
  }
  $insert = $pdo->prepare(
    'INSERT INTO clan_events(
       clan_id,created_by,title,description,location_name,latitude,longitude,
       starts_at,ends_at,capacity
     ) VALUES(?,?,?,?,?,?,?,?,?,?)'
  );
  $insert->execute([
    $clanId,$userId,$title,$description,$locationName,
    $coordinates[0],$coordinates[1],$startsAt,$endsAt,$capacity,
  ]);
  return (int)$pdo->lastInsertId();
}

function ben_clan_event_rsvp(PDO $pdo, int $clanId, int $eventId, int $userId, string $status): array {
  ben_clan_activity_assert_member($pdo, $clanId, $userId);
  if (!in_array($status, ['going','interested','cancel'], true)) {
    throw new DomainException('Etkinlik katılım durumu geçersiz.', 422);
  }
  $eventQuery = $pdo->prepare(
    'SELECT id,starts_at,capacity,status FROM clan_events WHERE id=? AND clan_id=?'
  );
  $eventQuery->execute([$eventId, $clanId]);
  $event = $eventQuery->fetch(PDO::FETCH_ASSOC);
  if (!is_array($event) || $event['status'] !== 'active') {
    throw new DomainException('Etkinlik bulunamadı veya kapatılmış.', 404);
  }
  if (new DateTimeImmutable((string)$event['starts_at'], new DateTimeZone('UTC')) <= new DateTimeImmutable('now', new DateTimeZone('UTC'))) {
    throw new DomainException('Başlamış etkinliğe yeni katılım alınmıyor.', 409);
  }
  if ($status === 'cancel') {
    $pdo->prepare('DELETE FROM clan_event_attendees WHERE event_id=? AND user_id=?')->execute([$eventId, $userId]);
    return ['status' => 'none'];
  }
  if ($status === 'going' && $event['capacity'] !== null) {
    $count = $pdo->prepare(
      "SELECT COUNT(*) FROM clan_event_attendees WHERE event_id=? AND status IN ('going','attended') AND user_id<>?"
    );
    $count->execute([$eventId, $userId]);
    if ((int)$count->fetchColumn() >= (int)$event['capacity']) {
      throw new DomainException('Etkinlik katılımcı sınırına ulaştı.', 409);
    }
  }
  $pdo->prepare(
    'INSERT INTO clan_event_attendees(event_id,clan_id,user_id,status)
     VALUES(?,?,?,?)
     ON CONFLICT(event_id,user_id) DO UPDATE SET
       status=excluded.status,updated_at=CURRENT_TIMESTAMP'
  )->execute([$eventId,$clanId,$userId,$status]);
  return ['status' => $status];
}

function ben_clan_cancel_event(PDO $pdo, int $clanId, int $eventId, int $userId): void {
  $membership = ben_clan_activity_assert_member($pdo, $clanId, $userId);
  $event = $pdo->prepare('SELECT created_by,status FROM clan_events WHERE id=? AND clan_id=?');
  $event->execute([$eventId, $clanId]);
  $row = $event->fetch(PDO::FETCH_ASSOC);
  if (!is_array($row) || $row['status'] !== 'active') {
    throw new DomainException('Etkinlik bulunamadı veya zaten kapatılmış.', 404);
  }
  if ((int)$row['created_by'] !== $userId && !in_array($membership['role'], ['owner','admin'], true)) {
    throw new DomainException('Bu etkinliği kapatma yetkin yok.', 403);
  }
  $pdo->prepare("UPDATE clan_events SET status='cancelled',updated_at=CURRENT_TIMESTAMP WHERE id=?")->execute([$eventId]);
}

function ben_clan_event_mark_attended(PDO $pdo, int $clanId, int $eventId, int $userId, int $targetUserId): void {
  ben_clan_activity_assert_manager($pdo, $clanId, $userId);
  $event = $pdo->prepare('SELECT starts_at,status FROM clan_events WHERE id=? AND clan_id=?');
  $event->execute([$eventId, $clanId]);
  $row = $event->fetch(PDO::FETCH_ASSOC);
  if (!is_array($row) || $row['status'] !== 'active') {
    throw new DomainException('Etkinlik bulunamadı veya kapatılmış.', 404);
  }
  if (new DateTimeImmutable((string)$row['starts_at'], new DateTimeZone('UTC')) > new DateTimeImmutable('now', new DateTimeZone('UTC'))) {
    throw new DomainException('Etkinlik başlamadan katılım doğrulanamaz.', 409);
  }
  ben_clan_activity_assert_member($pdo, $clanId, $targetUserId);
  $attendee = $pdo->prepare(
    "UPDATE clan_event_attendees SET status='attended',updated_at=CURRENT_TIMESTAMP
     WHERE event_id=? AND clan_id=? AND user_id=? AND status='going'"
  );
  $attendee->execute([$eventId,$clanId,$targetUserId]);
  if ($attendee->rowCount() !== 1) {
    throw new DomainException('Doğrulanacak etkinlik katılımı bulunamadı.', 404);
  }
}

function ben_clan_create_mission(PDO $pdo, int $clanId, int $userId, array $input): int {
  ben_clan_activity_assert_manager($pdo, $clanId, $userId);
  $title = trim((string)($input['title'] ?? ''));
  $description = trim((string)($input['description'] ?? ''));
  $locationName = trim((string)($input['location_name'] ?? ''));
  ben_trust_moderation_check_text($title, 'clan mission title');
  ben_trust_moderation_check_text($description, 'clan mission description');
  ben_trust_moderation_check_text($locationName, 'clan mission location');
  if (ben_clan_activity_length($title) < 3 || ben_clan_activity_length($title) > 70) {
    throw new DomainException('Görev adı 3-70 karakter arasında olmalı.', 422);
  }
  if (ben_clan_activity_length($description) > 500) {
    throw new DomainException('Görev açıklaması en fazla 500 karakter olmalı.', 422);
  }
  if ($locationName !== '' && ben_clan_activity_length($locationName) > 140) {
    throw new DomainException('Görev konumu en fazla 140 karakter olmalı.', 422);
  }
  $coordinates = ben_clan_activity_coordinates($input['latitude'] ?? null, $input['longitude'] ?? null, false);
  if (($coordinates === null) !== ($locationName === '')) {
    throw new DomainException('Görev konumu adı ve harita koordinatı birlikte eklenmeli.', 422);
  }
  if ($coordinates !== null && ben_clan_activity_length($locationName) < 2) {
    throw new DomainException('Konum hedefi için yer adı gerekli.', 422);
  }
  $target = filter_var($input['target_count'] ?? null, FILTER_VALIDATE_INT);
  if ($target === false || $target < 2 || $target > 500) {
    throw new DomainException('Ortak görev hedefi 2-500 üye arasında olmalı.', 422);
  }
  $endsAt = ben_clan_activity_datetime($input['ends_at'] ?? null, 'Son katılım');
  $end = new DateTimeImmutable($endsAt, new DateTimeZone('UTC'));
  $now = new DateTimeImmutable('now', new DateTimeZone('UTC'));
  if ($end <= $now || $end > $now->modify('+90 days')) {
    throw new DomainException('Ortak görev en fazla 90 gün açık kalabilir.', 422);
  }
  $insert = $pdo->prepare(
    'INSERT INTO clan_missions(
       clan_id,created_by,title,description,target_count,location_name,latitude,longitude,ends_at
     ) VALUES(?,?,?,?,?,?,?,?,?)'
  );
  $insert->execute([
    $clanId,$userId,$title,$description,$target,$locationName !== '' ? $locationName : null,
    $coordinates[0] ?? null,$coordinates[1] ?? null,$endsAt,
  ]);
  return (int)$pdo->lastInsertId();
}

function ben_clan_mission_contribute(
  PDO $pdo,
  int $clanId,
  int $missionId,
  int $userId,
  mixed $latitude,
  mixed $longitude,
  mixed $accuracy
): array {
  ben_clan_activity_assert_member($pdo, $clanId, $userId);
  $statement = $pdo->prepare(
    'SELECT id,target_count,latitude,longitude,ends_at,status
     FROM clan_missions WHERE id=? AND clan_id=?'
  );
  $statement->execute([$missionId, $clanId]);
  $mission = $statement->fetch(PDO::FETCH_ASSOC);
  if (!is_array($mission) || $mission['status'] !== 'active') {
    throw new DomainException('Ortak görev aktif değil.', 409);
  }
  if (new DateTimeImmutable((string)$mission['ends_at'], new DateTimeZone('UTC')) <= new DateTimeImmutable('now', new DateTimeZone('UTC'))) {
    $pdo->prepare("UPDATE clan_missions SET status='expired',updated_at=CURRENT_TIMESTAMP WHERE id=? AND status='active'")->execute([$missionId]);
    throw new DomainException('Bu ortak görevin süresi dolmuş.', 409);
  }
  if ($mission['latitude'] !== null && $mission['longitude'] !== null) {
    $coords = ben_clan_activity_coordinates($latitude, $longitude, true);
    if ($accuracy !== null && $accuracy !== '' && (!is_numeric($accuracy) || (float)$accuracy < 0 || (float)$accuracy > 200)) {
      throw new DomainException('Konum doğruluğu yeterli değil. Daha açık bir konumla tekrar dene.', 422);
    }
    $distance = ben_clan_activity_distance_m(
      (float)$mission['latitude'], (float)$mission['longitude'], $coords[0], $coords[1]
    );
    if ($distance > 250) {
      throw new DomainException('Görev konumunun 250 metre yakınında olmalısın.', 403);
    }
  }
  $pdo->beginTransaction();
  try {
    // The submitted position is used only for the geofence check above.
    // Exact participant coordinates are deliberately not persisted.
    $pdo->prepare(
      'INSERT INTO clan_mission_contributions(mission_id,clan_id,user_id)
       VALUES(?,?,?)
       ON CONFLICT(mission_id,user_id) DO NOTHING'
    )->execute([$missionId,$clanId,$userId]);
    $alreadyContributed = (int)$pdo->query('SELECT changes()')->fetchColumn() === 0;
    $count = $pdo->prepare('SELECT COUNT(*) FROM clan_mission_contributions WHERE mission_id=?');
    $count->execute([$missionId]);
    $progress = (int)$count->fetchColumn();
    $completed = $progress >= (int)$mission['target_count'];
    if ($completed) {
      $pdo->prepare(
        "UPDATE clan_missions SET status='completed',updated_at=CURRENT_TIMESTAMP
         WHERE id=? AND status='active'"
      )->execute([$missionId]);
    }
    $pdo->commit();
    return [
      'already_contributed' => $alreadyContributed,
      'progress_count' => $progress,
      'target_count' => (int)$mission['target_count'],
      'status' => $completed ? 'completed' : 'active',
    ];
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}

function ben_clan_cancel_mission(PDO $pdo, int $clanId, int $missionId, int $userId): void {
  ben_clan_activity_assert_manager($pdo, $clanId, $userId);
  $statement = $pdo->prepare(
    "UPDATE clan_missions SET status='cancelled',updated_at=CURRENT_TIMESTAMP
     WHERE id=? AND clan_id=? AND status='active'"
  );
  $statement->execute([$missionId,$clanId]);
  if ($statement->rowCount() !== 1) {
    throw new DomainException('Aktif ortak görev bulunamadı.', 404);
  }
}


/**
 * Map discovery projection. Public clans expose their upcoming events;
 * private/approval clans expose events only to their active members.
 *
 * @return list<array<string,mixed>>
 */
function ben_clan_map_event_list(PDO $pdo, int $viewerId, array $query): array {
  if ($viewerId <= 0) {
    throw new DomainException('Harita etkinlikleri için oturum açmalısın.', 401);
  }
  foreach (['south','west','north','east'] as $key) {
    if (!array_key_exists($key, $query) || !is_numeric($query[$key])) {
      throw new DomainException('Harita alanı geçersiz.', 422);
    }
  }
  $south = (float)$query['south'];
  $west = (float)$query['west'];
  $north = (float)$query['north'];
  $east = (float)$query['east'];
  if (!is_finite($south) || !is_finite($west) || !is_finite($north) || !is_finite($east) ||
      $south < -90 || $north > 90 || $south >= $north ||
      $west < -180 || $west > 180 || $east < -180 || $east > 180) {
    throw new DomainException('Harita koordinatları geçersiz.', 422);
  }

  $longitudePredicate = $west <= $east
    ? 'e.longitude BETWEEN ? AND ?'
    : '(e.longitude>=? OR e.longitude<=?)';
  $statement = $pdo->prepare(
    "SELECT e.id AS event_id,e.clan_id,e.title,e.description,e.location_name,
            e.latitude,e.longitude,e.starts_at,e.ends_at,e.capacity,
            c.name AS clan_name,c.category AS clan_category,c.join_policy,
            (SELECT COUNT(*) FROM clan_members cm
             WHERE cm.clan_id=e.clan_id AND cm.status='active') AS member_count,
            (SELECT COUNT(*) FROM clan_event_attendees a
             WHERE a.event_id=e.id AND a.status IN ('going','attended')) AS going_count,
            (SELECT cm.status FROM clan_members cm
             WHERE cm.clan_id=e.clan_id AND cm.user_id=?) AS membership_status,
            (SELECT a.status FROM clan_event_attendees a
             WHERE a.event_id=e.id AND a.user_id=?) AS viewer_status
     FROM clan_events e
     JOIN clans c ON c.id=e.clan_id
     WHERE c.status='active' AND e.status='active'
       AND e.ends_at>=CURRENT_TIMESTAMP
       AND (c.join_policy='open' OR EXISTS(
         SELECT 1 FROM clan_members own
         WHERE own.clan_id=e.clan_id AND own.user_id=? AND own.status='active'
       ))
       AND e.latitude BETWEEN ? AND ?
       AND $longitudePredicate
     ORDER BY e.starts_at ASC,e.id ASC LIMIT 120"
  );
  $statement->execute([
    $viewerId,$viewerId,$viewerId,$south,$north,$west,$east,
  ]);
  $events = $statement->fetchAll(PDO::FETCH_ASSOC);
  foreach ($events as &$event) {
    foreach (['event_id','clan_id','member_count','going_count'] as $key) {
      $event[$key] = (int)$event[$key];
    }
    $event['latitude'] = (float)$event['latitude'];
    $event['longitude'] = (float)$event['longitude'];
    $event['capacity'] = $event['capacity'] === null ? null : (int)$event['capacity'];
  }
  unset($event);
  return $events;
}

function ben_dispatch_clan_activity_routes(PDO $pdo, string $path, string $method, array $input, array $query = []): void {
  if ($path === 'map/clan-events' && $method === 'GET') {
    $userId = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'clan-map-events:' . $userId, 120, 60);
    try {
      ben_json(['events' => ben_clan_map_event_list($pdo, $userId, $query)]);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(), $status, 'INVALID_CLAN_MAP_QUERY');
    }
  }
  if (preg_match('#^clans/(\d+)/activities$#', $path, $match) && $method === 'GET') {
    $clanId = (int)$match[1];
    $userId = ben_require_user_id($pdo);
    try {
      ben_clan_activity_assert_member($pdo, $clanId, $userId);
      ben_json([
        'events' => ben_clan_event_list($pdo, $clanId, $userId),
        'missions' => ben_clan_mission_list($pdo, $clanId, $userId),
      ]);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(), $status, 'CLAN_ACTIVITY_FORBIDDEN');
    }
  }

  if (preg_match('#^clans/(\d+)/events$#', $path, $match) && $method === 'POST') {
    $clanId = (int)$match[1];
    $userId = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'clan-event-create:' . $userId, 12, 3600);
    try {
      $id = ben_clan_create_event($pdo, $clanId, $userId, $input);
      http_response_code(201);
      ben_json(['ok' => true, 'id' => $id]);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(), $status, 'INVALID_CLAN_EVENT');
    }
  }

  if (preg_match('#^clans/(\d+)/events/(\d+)/rsvp$#', $path, $match) && $method === 'POST') {
    $clanId = (int)$match[1];
    $eventId = (int)$match[2];
    $userId = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'clan-event-rsvp:' . $userId, 120, 3600);
    try {
      ben_json(['ok' => true] + ben_clan_event_rsvp(
        $pdo, $clanId, $eventId, $userId, (string)($input['status'] ?? '')
      ));
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(), $status, 'CLAN_EVENT_RSVP_FAILED');
    }
  }

  if (preg_match('#^clans/(\d+)/events/(\d+)/cancel$#', $path, $match) && $method === 'POST') {
    $clanId = (int)$match[1];
    $eventId = (int)$match[2];
    $userId = ben_require_user_id($pdo);
    try {
      ben_clan_cancel_event($pdo, $clanId, $eventId, $userId);
      ben_ok(['cancelled' => true]);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(), $status, 'CLAN_EVENT_CANCEL_FAILED');
    }
  }

  if (preg_match('#^clans/(\d+)/events/(\d+)/attendance$#', $path, $match) && $method === 'POST') {
    $clanId = (int)$match[1];
    $eventId = (int)$match[2];
    $targetUserId = (int)($input['user_id'] ?? 0);
    $userId = ben_require_user_id($pdo);
    try {
      ben_clan_event_mark_attended($pdo, $clanId, $eventId, $userId, $targetUserId);
      ben_ok(['attended' => true]);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(), $status, 'CLAN_EVENT_ATTENDANCE_FAILED');
    }
  }

  if (preg_match('#^clans/(\d+)/missions$#', $path, $match) && $method === 'POST') {
    $clanId = (int)$match[1];
    $userId = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'clan-mission-create:' . $userId, 10, 3600);
    try {
      $id = ben_clan_create_mission($pdo, $clanId, $userId, $input);
      http_response_code(201);
      ben_json(['ok' => true, 'id' => $id]);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(), $status, 'INVALID_CLAN_MISSION');
    }
  }

  if (preg_match('#^clans/(\d+)/missions/(\d+)/contribute$#', $path, $match) && $method === 'POST') {
    $clanId = (int)$match[1];
    $missionId = (int)$match[2];
    $userId = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'clan-mission-contribute:' . $userId, 40, 3600);
    try {
      $result = ben_clan_mission_contribute(
        $pdo,$clanId,$missionId,$userId,
        $input['latitude'] ?? null,$input['longitude'] ?? null,$input['accuracy'] ?? null
      );
      ben_json(['ok' => true] + $result);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(), $status, 'CLAN_MISSION_CONTRIBUTION_FAILED');
    }
  }

  if (preg_match('#^clans/(\d+)/missions/(\d+)/cancel$#', $path, $match) && $method === 'POST') {
    $clanId = (int)$match[1];
    $missionId = (int)$match[2];
    $userId = ben_require_user_id($pdo);
    try {
      ben_clan_cancel_mission($pdo, $clanId, $missionId, $userId);
      ben_ok(['cancelled' => true]);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(), $status, 'CLAN_MISSION_CANCEL_FAILED');
    }
  }
}
