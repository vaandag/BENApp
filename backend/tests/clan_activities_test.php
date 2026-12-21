<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/social/clans.php';
require __DIR__ . '/../modules/social/clan_activities.php';

function expect_activity(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}

function expect_activity_error(callable $action, int $status, string $message): void {
  try {
    $action();
  } catch (DomainException $error) {
    if ((int)$error->getCode() !== $status) {
      throw new RuntimeException($message . ' (unexpected status ' . $error->getCode() . ')');
    }
    return;
  }
  throw new RuntimeException($message . ' (no exception)');
}

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
ben_migrate($pdo);

$user = $pdo->prepare('INSERT INTO users(username,email,password_hash) VALUES(?,?,?)');
$userIds = [];
foreach (['owner','admin','member-one','member-two'] as $name) {
  $user->execute([$name, $name . '@example.test', 'hash']);
  $userIds[$name] = (int)$pdo->lastInsertId();
}
$ownerId = $userIds['owner'];
$adminId = $userIds['admin'];
$memberOneId = $userIds['member-one'];
$memberTwoId = $userIds['member-two'];

$pdo->prepare(
  'INSERT INTO clans(owner_id,name,description,category,join_policy) VALUES(?,?,?,?,?)'
)->execute([$ownerId,'İstanbul Kaşifleri','Birlikte keşif.','Keşif','open']);
$clanId = (int)$pdo->lastInsertId();
$member = $pdo->prepare(
  'INSERT INTO clan_members(clan_id,user_id,role,status) VALUES(?,?,?,?)'
);
$member->execute([$clanId,$ownerId,'owner','active']);
$member->execute([$clanId,$adminId,'admin','active']);
$member->execute([$clanId,$memberOneId,'member','active']);
$member->execute([$clanId,$memberTwoId,'member','active']);

$startsAt = gmdate('Y-m-d\TH:i:s\Z', time() + 7200);
$endsAt = gmdate('Y-m-d\TH:i:s\Z', time() + 10800);
$eventId = ben_clan_create_event($pdo, $clanId, $ownerId, [
  'title' => 'Sahil fotoğraf yürüyüşü',
  'description' => 'Birlikte yeni kareler keşfedelim.',
  'location_name' => 'Moda sahili',
  'latitude' => 40.9841,
  'longitude' => 29.0252,
  'starts_at' => $startsAt,
  'ends_at' => $endsAt,
  'capacity' => 2,
]);
expect_activity($eventId > 0, 'A valid clan event was not created.');

$mapBounds = ['south'=>40.9,'west'=>29.0,'north'=>41.0,'east'=>29.1];

// Map event discovery must use the dedicated partial spatial index so
// cancelled/no-coordinate records do not inflate the viewport scan.
$eventMapPlan = $pdo->prepare(
  "EXPLAIN QUERY PLAN
   SELECT e.id
   FROM clan_events e
   JOIN clans c ON c.id=e.clan_id
   WHERE c.status='active'
     AND e.status='active'
     AND e.ends_at>=CURRENT_TIMESTAMP
     AND (c.join_policy='open' OR EXISTS(
       SELECT 1 FROM clan_members own
       WHERE own.clan_id=e.clan_id
         AND own.user_id=?
         AND own.status='active'
     ))
     AND e.latitude BETWEEN ? AND ?
     AND e.longitude BETWEEN ? AND ?
   ORDER BY e.starts_at ASC,e.id ASC
   LIMIT 120"
);
$eventMapPlan->execute([
  $ownerId,
  $mapBounds['south'],
  $mapBounds['north'],
  $mapBounds['west'],
  $mapBounds['east'],
]);
$eventMapPlanText = implode(' ', array_column(
  $eventMapPlan->fetchAll(PDO::FETCH_ASSOC),
  'detail'
));
expect_activity(
  str_contains($eventMapPlanText, 'idx_clan_events_map_active_location'),
  'World map event discovery did not use its dedicated spatial index.'
);

$publicMapEvents = ben_clan_map_event_list($pdo,$ownerId,$mapBounds);
expect_activity(count($publicMapEvents) === 1, 'Open clan event did not appear in map discovery.');
expect_activity($publicMapEvents[0]['event_id'] === $eventId, 'Map discovery returned a different event.');
expect_activity($publicMapEvents[0]['clan_name'] === 'İstanbul Kaşifleri', 'Map event omitted its clan context.');
expect_activity($publicMapEvents[0]['latitude'] === 40.9841, 'Map event coordinates were not preserved.');

expect_activity(!ben_schema_column_exists($pdo,'clan_mission_contributions','latitude') && !ben_schema_column_exists($pdo,'clan_mission_contributions','longitude'), 'Precise participant coordinates must not be stored for mission verification.');
expect_activity(
  ben_clan_event_list($pdo,$clanId,$ownerId)[0]['location_name'] === 'Moda sahili',
  'Event list did not return its saved meeting point.'
);

expect_activity(
  ben_clan_event_rsvp($pdo,$clanId,$eventId,$ownerId,'going')['status'] === 'going',
  'Owner RSVP was not stored.'
);
ben_clan_event_rsvp($pdo,$clanId,$eventId,$memberOneId,'going');
expect_activity_error(
  fn() => ben_clan_event_rsvp($pdo,$clanId,$eventId,$memberTwoId,'going'),
  409,
  'The event capacity limit was not enforced.'
);
expect_activity_error(
  fn() => ben_clan_event_rsvp($pdo,$clanId,$eventId,$memberTwoId,'invalid'),
  422,
  'Invalid RSVP values were accepted.'
);
expect_activity_error(
  fn() => ben_clan_event_mark_attended($pdo,$clanId,$eventId,$adminId,$memberOneId),
  409,
  'Attendance was confirmed before the event started.'
);
$pdo->prepare("UPDATE clan_events SET starts_at=datetime('now','-1 minute') WHERE id=?")
  ->execute([$eventId]);
ben_clan_event_mark_attended($pdo,$clanId,$eventId,$adminId,$memberOneId);
$events = ben_clan_event_list($pdo,$clanId,$ownerId);
expect_activity($events[0]['attended_count'] === 1, 'Manager attendance confirmation was not counted.');
expect_activity($events[0]['viewer_status'] === 'going', 'Attendance projection lost the viewer status.');

$pdo->prepare("UPDATE clans SET join_policy='approval' WHERE id=?")->execute([$clanId]);
expect_activity(
  count(ben_clan_map_event_list($pdo,$ownerId,$mapBounds)) === 1,
  'An active member lost access to a private clan event on the map.'
);
expect_activity(
  count(ben_clan_map_event_list($pdo,999,$mapBounds)) === 0,
  'A non-member discovered a private clan event.'
);
expect_activity_error(
  fn() => ben_clan_map_event_list($pdo,$ownerId,['south'=>91,'west'=>29,'north'=>92,'east'=>30]),
  422,
  'Invalid map bounds were accepted for clan event discovery.'
);


expect_activity_error(
  fn() => ben_clan_create_event($pdo,$clanId,$memberOneId,[
    'title'=>'Invalid geo','location_name'=>'Somewhere','latitude'=>91,'longitude'=>29,
    'starts_at'=>$startsAt,'ends_at'=>$endsAt,
  ]),
  422,
  'Out-of-range event coordinates were accepted.'
);
expect_activity_error(
  fn() => ben_clan_event_list($pdo,$clanId,999),
  403,
  'A non-member accessed clan activities.'
);

$missionId = ben_clan_create_mission($pdo,$clanId,$adminId,[
  'title'=>'Üç farklı üye katkı versin',
  'description'=>'Ortak bir hedef.',
  'target_count'=>3,
  'ends_at'=>gmdate('Y-m-d\TH:i:s\Z',time()+86400),
]);
expect_activity_error(
  fn() => ben_clan_create_mission($pdo,$clanId,$memberOneId,[
    'title'=>'Yönetici olmayan görev','target_count'=>2,
    'ends_at'=>gmdate('Y-m-d\TH:i:s\Z',time()+86400),
  ]),
  403,
  'A non-manager created a clan mission.'
);
$first = ben_clan_mission_contribute($pdo,$clanId,$missionId,$ownerId,null,null,null);
expect_activity($first['progress_count'] === 1 && !$first['already_contributed'], 'First mission contribution did not count.');
$duplicate = ben_clan_mission_contribute($pdo,$clanId,$missionId,$ownerId,null,null,null);
expect_activity($duplicate['progress_count'] === 1 && $duplicate['already_contributed'], 'Duplicate mission contribution was counted twice.');
ben_clan_mission_contribute($pdo,$clanId,$missionId,$memberOneId,null,null,null);
$completed = ben_clan_mission_contribute($pdo,$clanId,$missionId,$memberTwoId,null,null,null);
expect_activity(
  $completed['progress_count'] === 3 && $completed['status'] === 'completed',
  'Mission did not complete at its unique-member target.'
);

$locationMissionId = ben_clan_create_mission($pdo,$clanId,$ownerId,[
  'title'=>'Moda noktasına uğra',
  'target_count'=>2,
  'location_name'=>'Moda sahili',
  'latitude'=>40.9841,
  'longitude'=>29.0252,
  'ends_at'=>gmdate('Y-m-d\TH:i:s\Z',time()+86400),
]);
expect_activity_error(
  fn() => ben_clan_mission_contribute($pdo,$clanId,$locationMissionId,$memberOneId,41.0,29.0252,10),
  403,
  'A contribution outside the geofence was accepted.'
);
$nearby = ben_clan_mission_contribute($pdo,$clanId,$locationMissionId,$memberOneId,40.9842,29.0252,12);
expect_activity($nearby['progress_count'] === 1, 'An in-range contribution was rejected.');
$locationMissions = ben_clan_mission_list($pdo,$clanId,$ownerId);
$locationRow = array_values(array_filter($locationMissions,static fn(array $row): bool => $row['id']===$locationMissionId))[0] ?? null;
expect_activity($locationRow !== null && $locationRow['viewer_contributed'] === false, 'Mission viewer projection is incorrect.');
$duplicateGeo = ben_clan_mission_contribute($pdo,$clanId,$locationMissionId,$memberOneId,40.9842,29.0252,12);
expect_activity($duplicateGeo['already_contributed'] && $duplicateGeo['progress_count'] === 1, 'A duplicate geofenced contribution was counted twice.');

echo "Clan event, RSVP, capacity, attendance, shared mission and geofence checks passed.\n";
