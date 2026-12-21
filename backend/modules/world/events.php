<?php
declare(strict_types=1);

require_once __DIR__ . '/../trust/content_filter.php';

/**
 * Public BEN World events are deliberately separate from clan_events.
 * User-created events stay pending until an administrator approves them.
 */

function ben_world_event_length(string $value): int {
  $length = preg_match_all('/./us', $value);
  return $length === false ? strlen($value) : $length;
}

/** @return array{0:float,1:float} */
function ben_world_event_coordinates(mixed $latitude, mixed $longitude): array {
  if (!is_numeric($latitude) || !is_numeric($longitude)) {
    throw new DomainException('Etkinlik için geçerli harita koordinatları gerekli.', 422);
  }
  $lat = (float)$latitude;
  $lng = (float)$longitude;
  if (!is_finite($lat) || !is_finite($lng) ||
      $lat < -90 || $lat > 90 || $lng < -180 || $lng > 180) {
    throw new DomainException('Etkinlik harita koordinatları geçersiz.', 422);
  }
  return [$lat, $lng];
}

function ben_world_event_datetime(mixed $value, string $label): string {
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

function ben_world_event_categories(): array {
  return [
    'concert', 'festival', 'meetup', 'exhibition', 'sports',
    'walking', 'workshop', 'community', 'other',
  ];
}

/**
 * Create a public event proposal. The caller cannot set status or moderation
 * fields: every proposal is pending until an administrator reviews it.
 */
function ben_world_event_create(PDO $pdo, int $organizerId, array $input): int {
  if ($organizerId <= 0) throw new DomainException('Oturum gerekli.', 401);

  $title = trim((string)($input['title'] ?? ''));
  $description = trim((string)($input['description'] ?? ''));
  $category = trim((string)($input['category'] ?? 'other'));
  $locationName = trim((string)($input['location_name'] ?? ''));

  ben_trust_moderation_check_text($title, 'world event title');
  ben_trust_moderation_check_text($description, 'world event description');
  ben_trust_moderation_check_text($locationName, 'world event location');

  if (ben_world_event_length($title) < 3 || ben_world_event_length($title) > 90) {
    throw new DomainException('Etkinlik adı 3-90 karakter arasında olmalı.', 422);
  }
  if (ben_world_event_length($description) > 2000) {
    throw new DomainException('Etkinlik açıklaması en fazla 2000 karakter olmalı.', 422);
  }
  if (!in_array($category, ben_world_event_categories(), true)) {
    throw new DomainException('Etkinlik kategorisi geçersiz.', 422);
  }
  if (ben_world_event_length($locationName) < 2 || ben_world_event_length($locationName) > 160) {
    throw new DomainException('Etkinlik konumu 2-160 karakter arasında olmalı.', 422);
  }

  [$latitude, $longitude] = ben_world_event_coordinates(
    $input['latitude'] ?? null,
    $input['longitude'] ?? null
  );
  $startsAt = ben_world_event_datetime($input['starts_at'] ?? null, 'Başlangıç');
  $endsAt = ben_world_event_datetime($input['ends_at'] ?? null, 'Bitiş');
  $now = new DateTimeImmutable('now', new DateTimeZone('UTC'));
  $start = new DateTimeImmutable($startsAt, new DateTimeZone('UTC'));
  $end = new DateTimeImmutable($endsAt, new DateTimeZone('UTC'));
  if ($start <= $now || $start > $now->modify('+365 days') ||
      $end <= $start || $end > $start->modify('+7 days')) {
    throw new DomainException('Etkinlik 365 gün içinde başlamalı ve en fazla 7 gün sürmeli.', 422);
  }

  $capacity = null;
  if (isset($input['capacity']) && $input['capacity'] !== '') {
    $parsedCapacity = filter_var($input['capacity'], FILTER_VALIDATE_INT);
    if ($parsedCapacity === false || $parsedCapacity < 2 || $parsedCapacity > 100000) {
      throw new DomainException('Katılımcı sınırı 2-100000 arasında olmalı.', 422);
    }
    $capacity = $parsedCapacity;
  }

  $insert = $pdo->prepare(
    "INSERT INTO world_events(
       organizer_id,title,description,category,location_name,latitude,longitude,
       starts_at,ends_at,capacity,status
     ) VALUES(?,?,?,?,?,?,?,?,?,?,'pending')"
  );
  $insert->execute([
    $organizerId,$title,$description,$category,$locationName,
    $latitude,$longitude,$startsAt,$endsAt,$capacity,
  ]);
  return (int)$pdo->lastInsertId();
}


/**
 * Organizer-only update. Any change to a future event returns it to moderation.
 * RSVP identities are preserved; reminders are recalculated after approval.
 */
function ben_world_event_update(PDO $pdo, int $eventId, int $organizerId, array $input): void {
  if ($eventId <= 0 || $organizerId <= 0) {
    throw new DomainException('Oturum veya etkinlik bilgisi geçersiz.', 401);
  }

  $title = trim((string)($input['title'] ?? ''));
  $description = trim((string)($input['description'] ?? ''));
  $category = trim((string)($input['category'] ?? 'other'));
  $locationName = trim((string)($input['location_name'] ?? ''));
  ben_trust_moderation_check_text($title, 'world event title');
  ben_trust_moderation_check_text($description, 'world event description');
  ben_trust_moderation_check_text($locationName, 'world event location');

  if (ben_world_event_length($title) < 3 || ben_world_event_length($title) > 90) {
    throw new DomainException('Etkinlik adı 3-90 karakter arasında olmalı.', 422);
  }
  if (ben_world_event_length($description) > 2000) {
    throw new DomainException('Etkinlik açıklaması en fazla 2000 karakter olmalı.', 422);
  }
  if (!in_array($category, ben_world_event_categories(), true)) {
    throw new DomainException('Etkinlik kategorisi geçersiz.', 422);
  }
  if (ben_world_event_length($locationName) < 2 || ben_world_event_length($locationName) > 160) {
    throw new DomainException('Etkinlik konumu 2-160 karakter arasında olmalı.', 422);
  }

  [$latitude, $longitude] = ben_world_event_coordinates(
    $input['latitude'] ?? null,
    $input['longitude'] ?? null
  );
  $startsAt = ben_world_event_datetime($input['starts_at'] ?? null, 'Başlangıç');
  $endsAt = ben_world_event_datetime($input['ends_at'] ?? null, 'Bitiş');
  $now = new DateTimeImmutable('now', new DateTimeZone('UTC'));
  $start = new DateTimeImmutable($startsAt, new DateTimeZone('UTC'));
  $end = new DateTimeImmutable($endsAt, new DateTimeZone('UTC'));
  if ($start <= $now || $start > $now->modify('+365 days') ||
      $end <= $start || $end > $start->modify('+7 days')) {
    throw new DomainException('Etkinlik 365 gün içinde başlamalı ve en fazla 7 gün sürmeli.', 422);
  }

  $capacity = null;
  if (isset($input['capacity']) && $input['capacity'] !== '') {
    $parsedCapacity = filter_var($input['capacity'], FILTER_VALIDATE_INT);
    if ($parsedCapacity === false || $parsedCapacity < 2 || $parsedCapacity > 100000) {
      throw new DomainException('Etkinlik katılımcı sınırı 2-100000 arasında olmalı.', 422);
    }
    $capacity = $parsedCapacity;
  }

  $pdo->beginTransaction();
  try {
    $eventQuery = $pdo->prepare(
      'SELECT organizer_id,status,starts_at,location_name,latitude,longitude FROM world_events WHERE id=?'
    );
    $eventQuery->execute([$eventId]);
    $event = $eventQuery->fetch(PDO::FETCH_ASSOC);
    if (!is_array($event)) throw new DomainException('Etkinlik bulunamadı.', 404);
    if ((int)$event['organizer_id'] !== $organizerId) {
      throw new DomainException('Yalnızca etkinliği düzenleyen kişi değişiklik yapabilir.', 403);
    }
    if (!in_array($event['status'], ['pending','active'], true)) {
      throw new DomainException('İncelemesi sonuçlanmış veya kapatılmış etkinlik düzenlenemez.', 409);
    }
    // This editor changes event information, not its physical place. Enforce
    // the locked map pin on the server too; clients cannot submit new coords.
    if ($locationName !== (string)$event['location_name'] ||
        abs($latitude - (float)$event['latitude']) > 0.0000001 ||
        abs($longitude - (float)$event['longitude']) > 0.0000001) {
      throw new DomainException(
        'Etkinlik konumu bu düzenleme ekranından değiştirilemez. Doğru yer için yeni bir etkinlik önerisi oluştur.',
        409
      );
    }
    if (new DateTimeImmutable((string)$event['starts_at'], new DateTimeZone('UTC')) <= $now) {
      throw new DomainException('Başlamış etkinlik artık düzenlenemez.', 409);
    }

    if ($capacity !== null) {
      $attendeeCount = $pdo->prepare(
        "SELECT COUNT(*) FROM world_event_attendees
         WHERE event_id=? AND status='going'"
      );
      $attendeeCount->execute([$eventId]);
      if ($capacity < (int)$attendeeCount->fetchColumn()) {
        throw new DomainException('Katılımcı sınırı mevcut katılımcı sayısından düşük olamaz.', 409);
      }
    }

    $update = $pdo->prepare(
      "UPDATE world_events
       SET title=?,description=?,category=?,location_name=?,latitude=?,longitude=?,
           starts_at=?,ends_at=?,capacity=?,status='pending',
           moderation_note='Organizatör güncellemesi yeniden inceleme bekliyor.',
           reviewed_by=NULL,reviewed_at=NULL,updated_at=CURRENT_TIMESTAMP
       WHERE id=? AND organizer_id=? AND status IN ('pending','active')"
    );
    $update->execute([
      $title,$description,$category,$locationName,$latitude,$longitude,
      $startsAt,$endsAt,$capacity,$eventId,$organizerId,
    ]);
    if ($update->rowCount() !== 1) {
      throw new DomainException('Etkinlik aynı anda değiştirildi; yeniden yükleyip dene.', 409);
    }

    // Delete delivered and undelivered windows so the revised schedule can
    // receive fresh 24-hour and 1-hour reminders after moderator approval.
    $pdo->prepare('DELETE FROM world_event_reminders WHERE event_id=?')->execute([$eventId]);

    $recipients = $pdo->prepare(
      "SELECT recipients.user_id
       FROM (
         SELECT organizer_id AS user_id FROM world_events WHERE id=?
         UNION
         SELECT user_id FROM world_event_attendees
         WHERE event_id=? AND status IN ('going','interested')
       ) recipients
       JOIN world_events e ON e.id=?
       WHERE NOT EXISTS(
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=recipients.user_id AND b.blocked_id=e.organizer_id)
            OR (b.blocker_id=e.organizer_id AND b.blocked_id=recipients.user_id)
       )"
    );
    $recipients->execute([$eventId,$eventId,$eventId]);
    $notify = $pdo->prepare(
      'INSERT INTO notifications(user_id,type,text,target_type,target_id,actor_user_id)
       VALUES(?,?,?,?,?,?)'
    );
    foreach ($recipients->fetchAll(PDO::FETCH_COLUMN) as $recipientId) {
      $notify->execute([
        (int)$recipientId,
        'world_event_status',
        (int)$recipientId === $organizerId
          ? 'Etkinlik güncellemen yeniden incelemeye alındı; onaylanana kadar haritada görünmeyecek.'
          : 'Katıldığın etkinlik güncellendi ve yeniden incelemeye alındı. Yeni bilgiler onay sonrası yayınlanacak.',
        'world_event',
        $eventId,
        $organizerId,
      ]);
    }

    $pdo->commit();
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}

/**
 * Viewport-bounded public map projection. west > east is the antimeridian case.
 *
 * @return list<array<string,mixed>>
 */
function ben_world_event_map_list(PDO $pdo, int $viewerId, array $query): array {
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

  $category = trim((string)($query['category'] ?? ''));
  if ($category !== '' && !in_array($category, ben_world_event_categories(), true)) {
    throw new DomainException('Etkinlik kategorisi geçersiz.', 422);
  }

  $longitudePredicate = $west <= $east
    ? 'e.longitude BETWEEN ? AND ?'
    : '(e.longitude>=? OR e.longitude<=?)';
  $sql = "SELECT e.id,e.id AS event_id,e.organizer_id,e.title,e.description,
                 e.category,e.location_name,e.latitude,e.longitude,
                 e.starts_at,e.ends_at,e.capacity,e.created_at,
                 u.username AS organizer_username,u.avatar_url AS organizer_avatar_url,
                 (SELECT COUNT(*) FROM world_event_attendees a
                  WHERE a.event_id=e.id AND a.status='going') AS going_count,
                 (SELECT COUNT(*) FROM world_event_attendees a
                  WHERE a.event_id=e.id AND a.status='interested') AS interested_count,
                 (SELECT a.status FROM world_event_attendees a
                  WHERE a.event_id=e.id AND a.user_id=?) AS viewer_status
          FROM world_events e INDEXED BY idx_world_events_active_location
          JOIN users u ON u.id=e.organizer_id
          WHERE e.status='active'
            AND e.ends_at>=CURRENT_TIMESTAMP
            AND e.latitude BETWEEN ? AND ?
            AND $longitudePredicate";
  $params = [$viewerId, $south, $north, $west, $east];
  if ($category !== '') {
    $sql .= ' AND e.category=?';
    $params[] = $category;
  }
  if ($viewerId > 0) {
    $sql .= ' AND NOT EXISTS (
      SELECT 1 FROM user_blocks b
      WHERE (b.blocker_id=? AND b.blocked_id=e.organizer_id)
         OR (b.blocker_id=e.organizer_id AND b.blocked_id=?)
    )';
    $params[] = $viewerId;
    $params[] = $viewerId;
  }
  $limit = max(1, min(120, (int)($query['limit'] ?? 120)));
  $sql .= ' ORDER BY e.starts_at ASC,e.id ASC LIMIT ' . $limit;

  $statement = $pdo->prepare($sql);
  $statement->execute($params);
  $events = $statement->fetchAll(PDO::FETCH_ASSOC);
  foreach ($events as &$event) {
    foreach (['id','event_id','organizer_id','going_count','interested_count'] as $key) {
      $event[$key] = (int)$event[$key];
    }
    $event['latitude'] = (float)$event['latitude'];
    $event['longitude'] = (float)$event['longitude'];
    $event['capacity'] = $event['capacity'] === null ? null : (int)$event['capacity'];
  }
  unset($event);
  return $events;
}

/** Public event detail; an organizer may also inspect their pending proposal. */
function ben_world_event_detail(PDO $pdo, int $eventId, int $viewerId): array {
  $statement = $pdo->prepare(
    "SELECT e.id,e.organizer_id,e.title,e.description,e.category,e.location_name,
            e.latitude,e.longitude,e.starts_at,e.ends_at,e.capacity,e.status,
            e.moderation_note,e.created_at,u.username AS organizer_username,
            u.avatar_url AS organizer_avatar_url,
            (SELECT COUNT(*) FROM world_event_attendees a
             WHERE a.event_id=e.id AND a.status='going') AS going_count,
            (SELECT COUNT(*) FROM world_event_attendees a
             WHERE a.event_id=e.id AND a.status='interested') AS interested_count,
            (SELECT a.status FROM world_event_attendees a
             WHERE a.event_id=e.id AND a.user_id=?) AS viewer_status
     FROM world_events e JOIN users u ON u.id=e.organizer_id
     WHERE e.id=?
       AND (
         e.status='active'
         OR e.organizer_id=?
         OR EXISTS(
           SELECT 1 FROM world_event_attendees own
           WHERE own.event_id=e.id AND own.user_id=?
         )
       )
       AND (
         ?<=0 OR NOT EXISTS(
           SELECT 1 FROM user_blocks b
           WHERE (b.blocker_id=? AND b.blocked_id=e.organizer_id)
              OR (b.blocker_id=e.organizer_id AND b.blocked_id=?)
         )
       )"
  );
  $statement->execute([
    $viewerId,$eventId,$viewerId,$viewerId,
    $viewerId,$viewerId,$viewerId,
  ]);
  $event = $statement->fetch(PDO::FETCH_ASSOC);
  if (!is_array($event)) throw new DomainException('Etkinlik bulunamadı.', 404);
  foreach (['id','organizer_id','going_count','interested_count'] as $key) {
    $event[$key] = (int)$event[$key];
  }
  $event['latitude'] = (float)$event['latitude'];
  $event['longitude'] = (float)$event['longitude'];
  $event['capacity'] = $event['capacity'] === null ? null : (int)$event['capacity'];
  return $event;
}

/** RSVP transaction serializes capacity checks before inserting attendees. */
function ben_world_event_rsvp(PDO $pdo, int $eventId, int $userId, string $status): array {
  if ($userId <= 0) throw new DomainException('Oturum gerekli.', 401);
  if (!in_array($status, ['going','interested','cancel'], true)) {
    throw new DomainException('Etkinlik katılım durumu geçersiz.', 422);
  }

  $eventQuery = $pdo->prepare(
    "SELECT id,organizer_id,starts_at,capacity,status
     FROM world_events WHERE id=? AND status='active'"
  );
  $eventQuery->execute([$eventId]);
  $event = $eventQuery->fetch(PDO::FETCH_ASSOC);
  if (!is_array($event)) throw new DomainException('Etkinlik bulunamadı.', 404);
  if ((int)$event['organizer_id'] === $userId) {
    throw new DomainException('Kendi düzenlediğin etkinliğe katılım kaydı oluşturamazsın.', 422);
  }
  $blocked = $pdo->prepare(
    'SELECT 1 FROM user_blocks
     WHERE (blocker_id=? AND blocked_id=?) OR (blocker_id=? AND blocked_id=?)'
  );
  $blocked->execute([$userId,(int)$event['organizer_id'],(int)$event['organizer_id'],$userId]);
  if ($blocked->fetchColumn()) throw new DomainException('Bu etkinliğe erişilemiyor.', 404);
  if (new DateTimeImmutable((string)$event['starts_at'], new DateTimeZone('UTC')) <=
      new DateTimeImmutable('now', new DateTimeZone('UTC'))) {
    throw new DomainException('Başlamış etkinliğe yeni katılım alınmıyor.', 409);
  }

  $pdo->beginTransaction();
  try {
    // Acquire SQLite's write reservation before checking capacity. This keeps
    // concurrent RSVP requests from exceeding the configured limit.
    $pdo->prepare('UPDATE world_events SET updated_at=updated_at WHERE id=?')->execute([$eventId]);

    if ($status === 'cancel') {
      $pdo->prepare('DELETE FROM world_event_attendees WHERE event_id=? AND user_id=?')
        ->execute([$eventId,$userId]);
      $pdo->prepare(
        'DELETE FROM world_event_reminders
         WHERE event_id=? AND user_id=? AND delivered_at IS NULL'
      )->execute([$eventId,$userId]);
      $pdo->commit();
      return ['status'=>'none'];
    }

    if ($status === 'going' && $event['capacity'] !== null) {
      $count = $pdo->prepare(
        "SELECT COUNT(*) FROM world_event_attendees
         WHERE event_id=? AND status='going' AND user_id<>?"
      );
      $count->execute([$eventId,$userId]);
      if ((int)$count->fetchColumn() >= (int)$event['capacity']) {
        throw new DomainException('Etkinlik katılımcı sınırına ulaştı.', 409);
      }
    }

    $pdo->prepare(
      'INSERT INTO world_event_attendees(event_id,user_id,status)
       VALUES(?,?,?)
       ON CONFLICT(event_id,user_id) DO UPDATE SET
         status=excluded.status,updated_at=CURRENT_TIMESTAMP'
    )->execute([$eventId,$userId,$status]);

    if ($status === 'going') {
      ben_world_event_schedule_user_reminders(
        $pdo,$eventId,$userId,(string)$event['starts_at']
      );
    } else {
      $pdo->prepare(
        'DELETE FROM world_event_reminders
         WHERE event_id=? AND user_id=? AND delivered_at IS NULL'
      )->execute([$eventId,$userId]);
    }
    $pdo->commit();
    return ['status'=>$status];
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}

function ben_world_event_cancel(PDO $pdo, int $eventId, int $userId, bool $isAdmin): void {
  $statement = $pdo->prepare('SELECT organizer_id,status FROM world_events WHERE id=?');
  $statement->execute([$eventId]);
  $event = $statement->fetch(PDO::FETCH_ASSOC);
  if (!is_array($event) || !in_array($event['status'], ['pending','active'], true)) {
    throw new DomainException('Etkinlik bulunamadı veya kapatılmış.', 404);
  }
  if ((int)$event['organizer_id'] !== $userId && !$isAdmin) {
    throw new DomainException('Bu etkinliği kapatma yetkin yok.', 403);
  }
  $pdo->prepare(
    "UPDATE world_events SET status='cancelled',updated_at=CURRENT_TIMESTAMP
     WHERE id=? AND status IN ('pending','active')"
  )->execute([$eventId]);
  ben_world_event_cancel_side_effects($pdo,$eventId);
}

/** @return list<array<string,mixed>> */
function ben_world_admin_event_list(PDO $pdo, string $status, int $limit = 100): array {
  if (!in_array($status, ['pending','active','rejected','cancelled'], true)) {
    throw new DomainException('Etkinlik inceleme durumu geçersiz.', 422);
  }
  $limit = max(1, min(200, $limit));
  $statement = $pdo->prepare(
    "SELECT e.id,e.organizer_id,e.title,e.description,e.category,e.location_name,
            e.latitude,e.longitude,e.starts_at,e.ends_at,e.capacity,e.status,
            e.moderation_note,e.reviewed_by,e.reviewed_at,e.created_at,
            u.username AS organizer_username,
            (SELECT COUNT(*) FROM world_event_attendees a
             WHERE a.event_id=e.id AND a.status='going') AS going_count,
            (SELECT COUNT(*) FROM world_event_attendees a
             WHERE a.event_id=e.id AND a.status='interested') AS interested_count
     FROM world_events e JOIN users u ON u.id=e.organizer_id
     WHERE e.status=?
     ORDER BY e.created_at ASC,e.id ASC LIMIT $limit"
  );
  $statement->execute([$status]);
  return $statement->fetchAll(PDO::FETCH_ASSOC);
}

function ben_world_admin_set_event_status(
  PDO $pdo,
  int $eventId,
  int $adminId,
  string $status,
  string $moderationNote = ''
): void {
  if (!in_array($status, ['active','rejected','cancelled'], true)) {
    throw new DomainException('Etkinlik moderasyon kararı geçersiz.', 422);
  }
  if (ben_world_event_length($moderationNote) > 500) {
    throw new DomainException('Moderasyon notu en fazla 500 karakter olmalı.', 422);
  }
  $eventQuery = $pdo->prepare('SELECT starts_at,status FROM world_events WHERE id=?');
  $eventQuery->execute([$eventId]);
  $event = $eventQuery->fetch(PDO::FETCH_ASSOC);
  if (!is_array($event)) throw new DomainException('Etkinlik bulunamadı.', 404);
  if ($status === 'active' &&
      new DateTimeImmutable((string)$event['starts_at'], new DateTimeZone('UTC')) <=
      new DateTimeImmutable('now', new DateTimeZone('UTC'))) {
    throw new DomainException('Başlamış etkinlik yayına alınamaz.', 409);
  }

  $statement = $pdo->prepare(
    'UPDATE world_events
     SET status=?,moderation_note=?,reviewed_by=?,reviewed_at=CURRENT_TIMESTAMP,
         updated_at=CURRENT_TIMESTAMP
     WHERE id=?'
  );
  $statement->execute([$status,$moderationNote,$adminId,$eventId]);

  if ($status === 'active') {
    ben_world_event_schedule_all_attendee_reminders($pdo,$eventId);
    $organizer = $pdo->prepare('SELECT organizer_id,title FROM world_events WHERE id=?');
    $organizer->execute([$eventId]);
    $event = $organizer->fetch(PDO::FETCH_ASSOC);
    if (is_array($event)) {
      $pdo->prepare(
        'INSERT INTO notifications(user_id,type,text,target_type,target_id,actor_user_id)
         VALUES(?,?,?,?,?,?)'
      )->execute([
        (int)$event['organizer_id'],
        'world_event_status',
        'Etkinlik önerin onaylandı ve BEN WORLD haritasında yayına alındı: ' . (string)$event['title'],
        'world_event',
        $eventId,
        $adminId,
      ]);
    }
  } elseif ($status === 'cancelled') {
    ben_world_event_cancel_side_effects($pdo,$eventId);
  } elseif ($status === 'rejected') {
    $organizer = $pdo->prepare('SELECT organizer_id,title FROM world_events WHERE id=?');
    $organizer->execute([$eventId]);
    $event = $organizer->fetch(PDO::FETCH_ASSOC);
    if (is_array($event)) {
      $pdo->prepare(
        'INSERT INTO notifications(user_id,type,text,target_type,target_id,actor_user_id)
         VALUES(?,?,?,?,?,?)'
      )->execute([
        (int)$event['organizer_id'],
        'world_event_status',
        'Etkinlik önerin reddedildi: ' . (string)$event['title'],
        'world_event',
        $eventId,
        $adminId,
      ]);
    }
  }
}


/**
 * Schedule 24-hour and one-hour in-app reminders for a single going attendee.
 * Unique(event,user,type) keys make RSVP retries harmless.
 */
function ben_world_event_schedule_user_reminders(
  PDO $pdo,
  int $eventId,
  int $userId,
  string $startsAt
): void {
  if ($eventId <= 0 || $userId <= 0) return;
  try {
    $start = new DateTimeImmutable($startsAt, new DateTimeZone('UTC'));
  } catch (Throwable) {
    return;
  }
  $now = new DateTimeImmutable('now', new DateTimeZone('UTC'));
  $insert = $pdo->prepare(
    'INSERT OR IGNORE INTO world_event_reminders(
       event_id,user_id,reminder_type,due_at
     ) VALUES(?,?,?,?)'
  );
  foreach ([['24h',86400],['1h',3600]] as [$type,$seconds]) {
    $due = $start->modify('-' . $seconds . ' seconds');
    if ($due <= $now) continue;
    $insert->execute([
      $eventId,
      $userId,
      $type,
      $due->format('Y-m-d H:i:s'),
    ]);
  }
}

/** Schedule reminders for the organizer and everyone who already RSVP'd going. */
function ben_world_event_schedule_all_attendee_reminders(PDO $pdo, int $eventId): void {
  $statement = $pdo->prepare(
    "SELECT e.organizer_id AS user_id,e.starts_at
     FROM world_events e
     WHERE e.id=? AND e.status='active'
     UNION
     SELECT a.user_id,e.starts_at
     FROM world_events e
     JOIN world_event_attendees a ON a.event_id=e.id AND a.status='going'
     WHERE e.id=? AND e.status='active'"
  );
  $statement->execute([$eventId,$eventId]);
  foreach ($statement->fetchAll(PDO::FETCH_ASSOC) as $row) {
    ben_world_event_schedule_user_reminders(
      $pdo,$eventId,(int)$row['user_id'],(string)$row['starts_at']
    );
  }
}

/** Cancel pending reminders and notify current attendees about event cancellation. */
function ben_world_event_cancel_side_effects(PDO $pdo, int $eventId): void {
  $pdo->prepare(
    'DELETE FROM world_event_reminders WHERE event_id=? AND delivered_at IS NULL'
  )->execute([$eventId]);

  $statement = $pdo->prepare(
    "SELECT recipients.user_id,e.title
     FROM world_events e
     JOIN (
       SELECT organizer_id AS user_id FROM world_events WHERE id=?
       UNION
       SELECT user_id FROM world_event_attendees
       WHERE event_id=? AND status IN ('going','interested')
     ) recipients ON 1=1
     WHERE e.id=?
       AND NOT EXISTS(
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=recipients.user_id AND b.blocked_id=e.organizer_id)
            OR (b.blocker_id=e.organizer_id AND b.blocked_id=recipients.user_id)
       )"
  );
  $statement->execute([$eventId,$eventId,$eventId]);
  $recipients = $statement->fetchAll(PDO::FETCH_ASSOC);
  if ($recipients === []) return;

  $notify = $pdo->prepare(
    'INSERT INTO notifications(user_id,type,text,target_type,target_id,actor_user_id)
     VALUES(?,?,?,?,?,NULL)'
  );
  foreach ($recipients as $recipient) {
    $notify->execute([
      (int)$recipient['user_id'],
      'world_event_cancelled',
      'Etkinlik iptal edildi: ' . (string)$recipient['title'],
      'world_event',
      $eventId,
    ]);
  }
}

/**
 * Deliver due reminders into BEN's in-app notification feed.
 * Delivery and notification insertion are committed together, so cron retries
 * cannot duplicate an alert after a partial failure.
 */
function ben_world_event_dispatch_due_reminders(PDO $pdo, int $limit = 100): int {
  $limit = max(1,min(200,$limit));
  $statement = $pdo->prepare(
    "SELECT r.id,r.event_id,r.user_id,r.reminder_type,e.title,e.organizer_id
     FROM world_event_reminders r
     JOIN world_events e ON e.id=r.event_id
     WHERE r.delivered_at IS NULL
       AND r.due_at<=CURRENT_TIMESTAMP
       AND e.status='active'
       AND e.ends_at>=CURRENT_TIMESTAMP
     ORDER BY r.due_at ASC,r.id ASC
     LIMIT $limit"
  );
  $statement->execute();
  $due = $statement->fetchAll(PDO::FETCH_ASSOC);
  $delivered = 0;

  foreach ($due as $row) {
    $pdo->beginTransaction();
    try {
      $claim = $pdo->prepare(
        "UPDATE world_event_reminders
         SET delivered_at=CURRENT_TIMESTAMP
         WHERE id=? AND delivered_at IS NULL
           AND EXISTS(
             SELECT 1 FROM world_events e
             WHERE e.id=world_event_reminders.event_id
               AND e.status='active'
               AND e.ends_at>=CURRENT_TIMESTAMP
           )
           AND NOT EXISTS(
             SELECT 1 FROM user_blocks b
             WHERE (b.blocker_id=? AND b.blocked_id=?)
                OR (b.blocker_id=? AND b.blocked_id=?)
           )"
      );
      $claim->execute([
        (int)$row['id'],
        (int)$row['user_id'],
        (int)$row['organizer_id'],
        (int)$row['organizer_id'],
        (int)$row['user_id'],
      ]);
      if ($claim->rowCount() > 0) {
        $label = $row['reminder_type'] === '24h' ? '24 saat' : '1 saat';
        $notification = $pdo->prepare(
          'INSERT INTO notifications(
             user_id,type,text,target_type,target_id,actor_user_id
           ) VALUES(?,?,?,?,?,NULL)'
        );
        $notification->execute([
          (int)$row['user_id'],
          'world_event_reminder',
          'Etkinliğin ' . $label . ' içinde başlıyor: ' . (string)$row['title'],
          'world_event',
          (int)$row['event_id'],
        ]);
        $delivered++;
      }
      $pdo->commit();
    } catch (Throwable $error) {
      if ($pdo->inTransaction()) $pdo->rollBack();
      throw $error;
    }
  }

  // Pending reminders for ended/cancelled events can never become deliverable.
  $pdo->exec(
    "DELETE FROM world_event_reminders
     WHERE delivered_at IS NULL
       AND EXISTS(
         SELECT 1 FROM world_events e
         WHERE e.id=world_event_reminders.event_id
           AND (e.status<>'active' OR e.ends_at<CURRENT_TIMESTAMP)
       )"
  );
  return $delivered;
}

/** Validate the event and current account's group-chat membership. */
function ben_world_event_require_chat_access(PDO $pdo, int $eventId, int $userId): array {
  if ($userId <= 0) throw new DomainException('Oturum gerekli.',401);
  $statement = $pdo->prepare(
    "SELECT e.id,e.organizer_id,e.title,e.status,e.ends_at,u.username AS organizer_username
     FROM world_events e JOIN users u ON u.id=e.organizer_id
     WHERE e.id=? AND e.status='active' AND e.ends_at>=CURRENT_TIMESTAMP"
  );
  $statement->execute([$eventId]);
  $event = $statement->fetch(PDO::FETCH_ASSOC);
  if (!is_array($event)) throw new DomainException('Etkinlik sohbeti artık kullanılamıyor.',404);

  $blocked = $pdo->prepare(
    'SELECT 1 FROM user_blocks
     WHERE (blocker_id=? AND blocked_id=?) OR (blocker_id=? AND blocked_id=?)'
  );
  $blocked->execute([
    $userId,(int)$event['organizer_id'],
    (int)$event['organizer_id'],$userId,
  ]);
  if ($blocked->fetchColumn()) {
    throw new DomainException('Bu etkinlik sohbetine erişilemiyor.',403);
  }

  if ((int)$event['organizer_id'] !== $userId) {
    $member = $pdo->prepare(
      "SELECT 1 FROM world_event_attendees
       WHERE event_id=? AND user_id=? AND status='going'"
    );
    $member->execute([$eventId,$userId]);
    if (!$member->fetchColumn()) {
      throw new DomainException('Etkinlik sohbeti yalnızca düzenleyen ve katılacağını bildirenlere açık.',403);
    }
  }
  return $event;
}

/** @return array{items:list<array<string,mixed>>,next_cursor:int} */
function ben_world_event_chat_list(
  PDO $pdo,
  int $eventId,
  int $userId,
  ?int $beforeId = null,
  int $limit = 50
): array {
  if ($eventId <= 0 || ($beforeId !== null && $beforeId <= 0) ||
      $limit < 1 || $limit > 100) {
    throw new DomainException('Etkinlik sohbeti sayfalama bilgisi geçersiz.',422);
  }
  ben_world_event_require_chat_access($pdo,$eventId,$userId);

  $sql = 'SELECT m.id,m.event_id,m.user_id,m.body,m.created_at,
                 u.username,u.avatar_url
          FROM world_event_chat_messages m
          JOIN users u ON u.id=m.user_id
          WHERE m.event_id=? AND m.id<?
            AND NOT EXISTS(
              SELECT 1 FROM user_blocks b
              WHERE (b.blocker_id=? AND b.blocked_id=m.user_id)
                 OR (b.blocker_id=m.user_id AND b.blocked_id=?)
            )';
  $cursor = $beforeId ?? PHP_INT_MAX;
  $statement = $pdo->prepare($sql . ' ORDER BY m.id DESC LIMIT ?');
  $statement->bindValue(1,$eventId,PDO::PARAM_INT);
  $statement->bindValue(2,$cursor,PDO::PARAM_INT);
  $statement->bindValue(3,$userId,PDO::PARAM_INT);
  $statement->bindValue(4,$userId,PDO::PARAM_INT);
  $statement->bindValue(5,$limit,PDO::PARAM_INT);
  $statement->execute();
  $rows = array_reverse($statement->fetchAll(PDO::FETCH_ASSOC));
  $nextCursor = $rows === [] ? 0 : (int)$rows[0]['id'];

  // Opening the chat clears its single outstanding group-message alert.
  $pdo->prepare(
    "UPDATE notifications SET is_read=1
     WHERE user_id=? AND type='world_event_chat'
       AND target_type='world_event' AND target_id=? AND is_read=0"
  )->execute([$userId,$eventId]);

  return ['items'=>$rows,'next_cursor'=>$nextCursor];
}

/** Insert an event-group message and one unread chat alert per recipient. */
function ben_world_event_chat_send(
  PDO $pdo,
  int $eventId,
  int $userId,
  string $body
): int {
  $body = trim($body);
  if (ben_world_event_length($body) < 1 || ben_world_event_length($body) > 2000) {
    throw new DomainException('Etkinlik mesajı 1-2000 karakter arasında olmalı.',422);
  }
  ben_trust_moderation_check_text($body,'world event chat');

  $pdo->beginTransaction();
  try {
    // Reserve the SQLite write lock before checking current membership/blocks.
    $pdo->prepare('UPDATE world_events SET updated_at=updated_at WHERE id=?')
      ->execute([$eventId]);
    $event = ben_world_event_require_chat_access($pdo,$eventId,$userId);

    $sender = $pdo->prepare('SELECT username FROM users WHERE id=?');
    $sender->execute([$userId]);
    $username = $sender->fetchColumn();
    if (!is_string($username)) throw new DomainException('Gönderen kullanıcı bulunamadı.',404);

    $insert = $pdo->prepare(
      'INSERT INTO world_event_chat_messages(event_id,user_id,body) VALUES(?,?,?)'
    );
    $insert->execute([$eventId,$userId,$body]);
    $messageId = (int)$pdo->lastInsertId();

    $preview = preg_match('/^.{0,120}/us',$body,$match) === 1
      ? $match[0]
      : substr($body,0,120);
    $notify = $pdo->prepare(
      "INSERT INTO notifications(
         user_id,type,text,target_type,target_id,actor_user_id
       )
       SELECT recipients.user_id,'world_event_chat',?, 'world_event', ?, ?
       FROM (
         SELECT organizer_id AS user_id FROM world_events WHERE id=?
         UNION
         SELECT user_id FROM world_event_attendees
         WHERE event_id=? AND status='going'
       ) recipients
       WHERE recipients.user_id<>?
         AND NOT EXISTS(
           SELECT 1 FROM user_blocks b
           WHERE (b.blocker_id=recipients.user_id AND b.blocked_id=?)
              OR (b.blocker_id=? AND b.blocked_id=recipients.user_id)
         )
         AND NOT EXISTS(
           SELECT 1 FROM notifications n
           WHERE n.user_id=recipients.user_id
             AND n.type='world_event_chat'
             AND n.target_type='world_event'
             AND n.target_id=?
             AND n.is_read=0
         )"
    );
    $notify->execute([
      '@' . $username . ': ' . $preview,
      $eventId,
      $userId,
      $eventId,
      $eventId,
      $userId,
      $userId,
      $userId,
      $eventId,
    ]);

    $pdo->commit();
    return $messageId;
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}

/**
 * World event API: public viewport read, authenticated proposal and RSVP,
 * owner cancellation, and administrator review.
 */
function ben_dispatch_world_event_routes(PDO $pdo, string $path, string $method, array $input, array $query): void {
  if ($path === 'world/events' && $method === 'GET') {
    $viewerId = ben_optional_user_id($pdo);
    $remoteAddress = trim((string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    ben_enforce_rate_limit($pdo, 'world-events-ip:' . hash('sha256', $remoteAddress), 180, 60);
    if ($viewerId > 0) ben_enforce_rate_limit($pdo, 'world-events-user:' . $viewerId, 120, 60);
    try {
      ben_json(['ok'=>true,'items'=>ben_world_event_map_list($pdo,$viewerId,$query)]);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(),$status,'INVALID_WORLD_EVENT_QUERY');
    }
  }

  if ($path === 'world/events' && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'world-event-create:' . $userId, 5, 3600);
    try {
      $id = ben_world_event_create($pdo,$userId,$input);
      http_response_code(201);
      ben_json(['ok'=>true,'id'=>$id,'status'=>'pending','message'=>'Etkinlik önerin incelemeye alındı.']);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(),$status,'INVALID_WORLD_EVENT');
    }
  }

  if (preg_match('#^world/events/([1-9][0-9]*)$#',$path,$match) && $method === 'GET') {
    $viewerId = ben_optional_user_id($pdo);
    try {
      ben_json(['ok'=>true,'event'=>ben_world_event_detail($pdo,(int)$match[1],$viewerId)]);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 404;
      ben_error($error->getMessage(),$status,'WORLD_EVENT_NOT_FOUND');
    }
  }


  if (preg_match('#^world/events/([1-9][0-9]*)/edit$#',$path,$match) && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'world-event-edit:' . $userId, 20, 3600);
    try {
      ben_world_event_update($pdo,(int)$match[1],$userId,$input);
      ben_ok(['updated'=>true,'status'=>'pending']);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(),$status,'WORLD_EVENT_EDIT_FAILED');
    }
  }

  if (preg_match('#^world/events/([1-9][0-9]*)/rsvp$#',$path,$match) && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'world-event-rsvp:' . $userId, 120, 3600);
    try {
      ben_json(['ok'=>true] + ben_world_event_rsvp(
        $pdo,(int)$match[1],$userId,(string)($input['status'] ?? '')
      ));
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(),$status,'WORLD_EVENT_RSVP_FAILED');
    }
  }

  if (preg_match('#^world/events/([1-9][0-9]*)/chat$#',$path,$match) && $method === 'GET') {
    $userId = ben_require_user_id($pdo);
    $eventId = (int)$match[1];
    ben_enforce_rate_limit($pdo, 'world-event-chat-read:' . $userId, 900, 3600);
    $rawBefore = trim((string)($query['before_id'] ?? ''));
    $beforeId = $rawBefore === '' ? null : (int)$rawBefore;
    $limit = max(1,min(100,(int)($query['limit'] ?? 50)));
    try {
      ben_json(['ok'=>true] + ben_world_event_chat_list(
        $pdo,$eventId,$userId,$beforeId,$limit
      ));
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error(
        $error->getMessage(),
        $status,
        $status === 403 ? 'WORLD_EVENT_CHAT_FORBIDDEN' : 'WORLD_EVENT_CHAT_UNAVAILABLE'
      );
    }
  }

  if (preg_match('#^world/events/([1-9][0-9]*)/chat$#',$path,$match) && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    $eventId = (int)$match[1];
    ben_enforce_rate_limit($pdo, 'world-event-chat-send:' . $userId, 120, 3600);
    try {
      $messageId = ben_world_event_chat_send(
        $pdo,$eventId,$userId,(string)($input['body'] ?? '')
      );
      ben_json(['ok'=>true,'id'=>$messageId]);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error(
        $error->getMessage(),
        $status,
        $status === 403 ? 'WORLD_EVENT_CHAT_FORBIDDEN' : 'INVALID_WORLD_EVENT_CHAT'
      );
    }
  }

  if (preg_match('#^world/events/([1-9][0-9]*)/cancel$#',$path,$match) && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    try {
      ben_world_event_cancel($pdo,(int)$match[1],$userId,ben_is_admin_user($userId));
      ben_ok(['cancelled'=>true]);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(),$status,'WORLD_EVENT_CANCEL_FAILED');
    }
  }

  if (str_starts_with($path, 'admin/world-events')) {
    $adminId = ben_require_user_id($pdo);
    if (!ben_is_admin_user($adminId)) ben_error('Yönetici yetkisi gerekli.',403,'ADMIN_REQUIRED');
    ben_enforce_rate_limit($pdo, 'admin-world-events:' . $adminId, 120, 3600);

    if ($path === 'admin/world-events' && $method === 'GET') {
      $status = trim((string)($query['status'] ?? 'pending'));
      try {
        ben_json(['ok'=>true,'items'=>ben_world_admin_event_list(
          $pdo,$status,(int)($query['limit'] ?? 100)
        )]);
      } catch (DomainException $error) {
        ben_error($error->getMessage(),422,'INVALID_WORLD_EVENT_REVIEW_QUERY');
      }
    }

    if (preg_match('#^admin/world-events/([1-9][0-9]*)/status$#',$path,$match) && $method === 'POST') {
      try {
        ben_world_admin_set_event_status(
          $pdo,(int)$match[1],$adminId,
          (string)($input['status'] ?? ''),
          trim((string)($input['moderation_note'] ?? ''))
        );
        ben_ok(['updated'=>true]);
      } catch (DomainException $error) {
        $status = (int)$error->getCode();
        $status = $status >= 400 && $status <= 599 ? $status : 422;
        ben_error($error->getMessage(),$status,'WORLD_EVENT_REVIEW_FAILED');
      }
    }
  }
}
