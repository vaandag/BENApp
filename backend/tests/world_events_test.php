<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
class WorldEventRouteResponse extends RuntimeException {
  public function __construct(public array $payload, public int $status = 200) {
    parent::__construct('Captured BEN JSON response.');
  }
}
$GLOBALS['world_event_test_user'] = 0;
function ben_optional_user_id(PDO $pdo): int { return 0; }
function ben_require_user_id(PDO $pdo): int {
  $id = (int)($GLOBALS['world_event_test_user'] ?? 0);
  if ($id <= 0) throw new DomainException('Oturum gerekli.', 401);
  return $id;
}
function ben_is_admin_user(int $userId): bool { return $userId === 5; }
function ben_enforce_rate_limit(PDO $pdo, string $bucket, int $limit, int $windowSeconds): void {}
function ben_json(array $payload, int $status = 200): void { throw new WorldEventRouteResponse($payload,$status); }
function ben_ok(array $payload = []): void { throw new WorldEventRouteResponse(['ok'=>true]+$payload,200); }
function ben_error(string $message, int $status = 400, ?string $code = null): void {
  throw new WorldEventRouteResponse(['ok'=>false,'message'=>$message,'code'=>$code],$status);
}

require __DIR__ . '/../modules/world/routes.php';

function expect_world_event(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}

function expect_world_event_error(callable $action, int $status, string $message): void {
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

$userInsert = $pdo->prepare('INSERT INTO users(username,email,password_hash) VALUES(?,?,?)');
$userIds = [];
foreach (['organizer','attendee-one','attendee-two','attendee-three','reviewer'] as $name) {
  $userInsert->execute([$name,$name . '@example.test','hash']);
  $userIds[$name] = (int)$pdo->lastInsertId();
}
$organizer = $userIds['organizer'];
$attendeeOne = $userIds['attendee-one'];
$attendeeTwo = $userIds['attendee-two'];
$attendeeThree = $userIds['attendee-three'];
$reviewer = $userIds['reviewer'];

$startsAt = gmdate('Y-m-d\TH:i:s\Z',time()+172800);
$endsAt = gmdate('Y-m-d\TH:i:s\Z',time()+176400);

$proposalId = ben_world_event_create($pdo,$organizer,[
  'title'=>'İstanbul açık hava fotoğraf buluşması',
  'description'=>'Şehirde birlikte fotoğraf çekelim.',
  'category'=>'meetup',
  'location_name'=>'Moda sahili',
  'latitude'=>40.9841,
  'longitude'=>29.0252,
  'starts_at'=>$startsAt,
  'ends_at'=>$endsAt,
  'capacity'=>2,
]);
expect_world_event($proposalId > 0,'A valid public World Event proposal was not created.');
$pending = $pdo->query('SELECT status FROM world_events WHERE id=' . $proposalId)->fetchColumn();
expect_world_event($pending === 'pending','User-supplied status bypassed the moderation queue.');
expect_world_event(
  count(ben_world_event_map_list($pdo,0,['south'=>40.9,'west'=>29.0,'north'=>41.0,'east'=>29.1])) === 0,
  'A pending proposal appeared in public map discovery.'
);
expect_world_event_error(
  fn() => ben_world_event_detail($pdo,$proposalId,0),
  404,
  'A visitor read another organizer’s pending event.'
);
expect_world_event(
  ben_world_event_detail($pdo,$proposalId,$organizer)['status'] === 'pending',
  'The organizer could not preview their own pending event.'
);
expect_world_event(
  count(ben_world_admin_event_list($pdo,'pending')) === 1,
  'The administrator queue did not include the pending proposal.'
);

$mapPlan = $pdo->prepare(
  "EXPLAIN QUERY PLAN
   SELECT e.id FROM world_events e INDEXED BY idx_world_events_active_location
   WHERE e.status='active'
     AND e.ends_at>=CURRENT_TIMESTAMP
     AND e.latitude BETWEEN ? AND ?
     AND e.longitude BETWEEN ? AND ?
   ORDER BY e.starts_at ASC,e.id ASC LIMIT 120"
);
$mapPlan->execute([40.9,41.0,29.0,29.1]);
$mapPlanText = implode(' ',array_column($mapPlan->fetchAll(PDO::FETCH_ASSOC),'detail'));
expect_world_event(
  str_contains($mapPlanText,'idx_world_events_active_location'),
  'World event viewport discovery did not use its dedicated partial spatial index.'
);

ben_world_admin_set_event_status($pdo,$proposalId,$reviewer,'active','Approved after review.');
$approved = ben_world_event_map_list(
  $pdo,0,['south'=>40.9,'west'=>29.0,'north'=>41.0,'east'=>29.1]
);
expect_world_event(count($approved) === 1,'An approved event was not returned inside the viewport.');
expect_world_event($approved[0]['event_id'] === $proposalId,'The map projection returned the wrong event ID.');
expect_world_event($approved[0]['organizer_username'] === 'organizer','The public map projection omitted organizer attribution.');
expect_world_event($approved[0]['going_count'] === 0,'The new event attendee count was not initialized.');
expect_world_event(
  ben_world_event_detail($pdo,$proposalId,0)['status'] === 'active',
  'A public visitor could not read the approved event.'
);

try {
  ben_dispatch_world_routes($pdo,'world/events','GET',[
    'south'=>40.9,'west'=>29.0,'north'=>41.0,'east'=>29.1,
  ],[]);
  throw new RuntimeException('The public World Events API route returned without a JSON response.');
} catch (WorldEventRouteResponse $response) {
  expect_world_event(
    ($response->payload['ok'] ?? false) === true &&
    count($response->payload['items'] ?? []) === 1,
    'The composed World API did not expose the approved viewport event response.'
  );
}

ben_world_event_rsvp($pdo,$proposalId,$attendeeOne,'going');
ben_world_event_rsvp($pdo,$proposalId,$attendeeTwo,'going');
expect_world_event_error(
  fn() => ben_world_event_rsvp($pdo,$proposalId,$attendeeThree,'going'),
  409,
  'The event RSVP capacity limit was not enforced.'
);
expect_world_event(
  ben_world_event_rsvp($pdo,$proposalId,$attendeeThree,'interested')['status'] === 'interested',
  'Interested RSVP should remain available when going capacity is full.'
);
expect_world_event(
  ben_world_event_rsvp($pdo,$proposalId,$attendeeOne,'cancel')['status'] === 'none',
  'RSVP cancellation did not remove the attendee record.'
);
expect_world_event(
  ben_world_event_rsvp($pdo,$proposalId,$attendeeThree,'going')['status'] === 'going',
  'A released place did not become available to another attendee.'
);
expect_world_event_error(
  fn() => ben_world_event_rsvp($pdo,$proposalId,$organizer,'going'),
  422,
  'An organizer RSVP was accepted.'
);
expect_world_event_error(
  fn() => ben_world_event_rsvp($pdo,$proposalId,$attendeeThree,'unknown'),
  422,
  'An invalid RSVP status was accepted.'
);

$viewerProjection = ben_world_event_map_list(
  $pdo,$attendeeThree,['south'=>40.9,'west'=>29.0,'north'=>41.0,'east'=>29.1]
);
expect_world_event(
  $viewerProjection[0]['viewer_status'] === 'going',
  'The viewer RSVP state was not projected onto the event map response.'
);
expect_world_event(
  $viewerProjection[0]['going_count'] === 2 &&
  $viewerProjection[0]['interested_count'] === 0,
  'The aggregate attendance counters are incorrect.'
);

// RSVP schedules one-hour and 24-hour reminders for going users and organizer.
$reminderRows = $pdo->prepare(
  'SELECT user_id,reminder_type,delivered_at FROM world_event_reminders WHERE event_id=?'
);
$reminderRows->execute([$proposalId]);
$scheduledReminders = $reminderRows->fetchAll(PDO::FETCH_ASSOC);
expect_world_event(count($scheduledReminders) === 6,'Reminder scheduler did not create one 24h and one 1h reminder for organizer and going users.');
expect_world_event(
  count(array_filter($scheduledReminders,static fn(array $row): bool =>
    (int)$row['user_id'] === $attendeeThree
  )) === 2,
  'A going attendee did not receive both reminder windows.'
);
$pdo->prepare(
  "UPDATE world_event_reminders
   SET due_at=datetime('now','-1 second')
   WHERE event_id=? AND user_id=? AND reminder_type='24h' AND delivered_at IS NULL"
)->execute([$proposalId,$attendeeTwo]);
$deliveredCount = ben_world_event_dispatch_due_reminders($pdo,50);
expect_world_event($deliveredCount === 1,'A due World Event reminder was not delivered.');
$reminderNotice = $pdo->prepare(
  "SELECT COUNT(*) FROM notifications
   WHERE user_id=? AND type='world_event_reminder'
     AND target_type='world_event' AND target_id=?"
);
$reminderNotice->execute([$attendeeTwo,$proposalId]);
expect_world_event((int)$reminderNotice->fetchColumn() === 1,'The reminder did not enter the in-app notification feed with an event destination.');
expect_world_event(
  ben_world_event_dispatch_due_reminders($pdo,50) === 0,
  'Re-running the reminder worker duplicated an already delivered reminder.'
);

// Event group chat is restricted to the organizer and going attendees.
$chatMessageId = ben_world_event_chat_send(
  $pdo,$proposalId,$attendeeThree,'Etkinlikte görüşürüz!'
);
expect_world_event($chatMessageId > 0,'A permitted attendee could not send an event chat message.');
$chatForTwo = ben_world_event_chat_list($pdo,$proposalId,$attendeeTwo,null,50);
expect_world_event(
  count($chatForTwo['items']) === 1 &&
  (int)$chatForTwo['items'][0]['id'] === $chatMessageId &&
  $chatForTwo['items'][0]['username'] === 'attendee-three',
  'Event chat did not return the authorized group message with its author.'
);
$chatNoticeCount = $pdo->prepare(
  "SELECT COUNT(*) FROM notifications
   WHERE user_id=? AND type='world_event_chat'
     AND target_type='world_event' AND target_id=? AND is_read=0"
);
$chatNoticeCount->execute([$attendeeTwo,$proposalId]);
expect_world_event((int)$chatNoticeCount->fetchColumn() === 0,'Opening event chat did not clear its unread group-message alert.');
ben_world_event_chat_send($pdo,$proposalId,$attendeeThree,'İkinci mesaj.');
$chatNoticeCount->execute([$attendeeTwo,$proposalId]);
expect_world_event((int)$chatNoticeCount->fetchColumn() === 1,'A new event message did not create a fresh unread alert.');
expect_world_event_error(
  fn() => ben_world_event_chat_list($pdo,$proposalId,$attendeeOne),
  403,
  'A user whose RSVP was cancelled retained event chat access.'
);
expect_world_event_error(
  fn() => ben_world_event_chat_send($pdo,$proposalId,$attendeeOne,'Yetkisiz mesaj'),
  403,
  'A non-attendee was allowed to post to event chat.'
);

// Exercise the public event chat routes as an authenticated going attendee.
$GLOBALS['world_event_test_user'] = $attendeeTwo;
try {
  ben_dispatch_world_routes(
    $pdo,'world/events/'.$proposalId.'/chat','GET',
    ['limit'=>'20'],[]
  );
  throw new RuntimeException('World event chat GET route returned without a response.');
} catch (WorldEventRouteResponse $response) {
  expect_world_event(
    $response->status === 200 &&
    ($response->payload['ok'] ?? false) === true &&
    count($response->payload['items'] ?? []) === 2,
    'World event chat GET route returned an invalid response.'
  );
}
try {
  ben_dispatch_world_routes(
    $pdo,'world/events/'.$proposalId.'/chat','POST',
    [],['body'=>'Route üzerinden mesaj']
  );
  throw new RuntimeException('World event chat POST route returned without a response.');
} catch (WorldEventRouteResponse $response) {
  expect_world_event(
    $response->status === 200 &&
    ($response->payload['ok'] ?? false) === true &&
    (int)($response->payload['id'] ?? 0) > 0,
    'World event chat POST route returned an invalid response.'
  );
}
$GLOBALS['world_event_test_user'] = 0;


$adminActiveEvents = ben_world_admin_event_list($pdo,'active');
$adminActiveEvent = array_values(array_filter(
  $adminActiveEvents,
  static fn(array $event): bool => (int)$event['id'] === $proposalId
))[0] ?? null;
expect_world_event(
  is_array($adminActiveEvent) &&
  (int)$adminActiveEvent['going_count'] === 2 &&
  (int)$adminActiveEvent['interested_count'] === 0,
  'The administrator event review response omitted real attendance aggregates.'
);


// A change to an active event returns it to moderation, clears old reminders
// and preserves existing attendee records.
$editableId = ben_world_event_create($pdo,$organizer,[
  'title'=>'Düzenlenebilir şehir buluşması','category'=>'meetup',
  'location_name'=>'Kadıköy','latitude'=>40.99,'longitude'=>29.03,
  'starts_at'=>$startsAt,'ends_at'=>$endsAt,'capacity'=>8,
]);
ben_world_admin_set_event_status($pdo,$editableId,$reviewer,'active');
ben_world_event_rsvp($pdo,$editableId,$attendeeThree,'going');
$oldReminderCount = $pdo->prepare(
  'SELECT COUNT(*) FROM world_event_reminders WHERE event_id=?'
);
$oldReminderCount->execute([$editableId]);
expect_world_event(
  (int)$oldReminderCount->fetchColumn() === 4,
  'The edit fixture did not schedule the expected organizer and attendee reminders.'
);
expect_world_event_error(
  fn() => ben_world_event_update($pdo,$editableId,$attendeeOne,[
    'title'=>'Yetkisiz düzenleme','category'=>'meetup','location_name'=>'Kadıköy',
    'latitude'=>40.99,'longitude'=>29.03,'starts_at'=>$startsAt,'ends_at'=>$endsAt,
  ]),
  403,
  'A non-organizer was allowed to edit a public event.'
);
expect_world_event_error(
  fn() => ben_world_event_update($pdo,$editableId,$organizer,[
    'title'=>'Yer değiştirme denemesi','category'=>'meetup',
    'location_name'=>'Farklı bir mekân','latitude'=>41.01,'longitude'=>29.10,
    'starts_at'=>$startsAt,'ends_at'=>$endsAt,'capacity'=>8,
  ]),
  409,
  'The organizer changed the physical event pin through the edit API.'
);
$revisedStartsAt = gmdate('Y-m-d\TH:i:s\Z',time()+259200);
$revisedEndsAt = gmdate('Y-m-d\TH:i:s\Z',time()+262800);
ben_world_event_update($pdo,$editableId,$organizer,[
  'title'=>'Güncellenmiş şehir buluşması',
  'description'=>'Güncellenen etkinlik açıklaması.',
  'category'=>'community',
  'location_name'=>'Kadıköy',
  'latitude'=>40.99,
  'longitude'=>29.03,
  'starts_at'=>$revisedStartsAt,
  'ends_at'=>$revisedEndsAt,
  'capacity'=>8,
]);
$revised = $pdo->prepare(
  'SELECT title,status,moderation_note,latitude,longitude FROM world_events WHERE id=?'
);
$revised->execute([$editableId]);
$revisedEvent = $revised->fetch(PDO::FETCH_ASSOC);
expect_world_event(
  $revisedEvent['status'] === 'pending' &&
  $revisedEvent['title'] === 'Güncellenmiş şehir buluşması' &&
  $revisedEvent['moderation_note'] !== '' &&
  (float)$revisedEvent['latitude'] === 40.99 &&
  (float)$revisedEvent['longitude'] === 29.03,
  'An organizer edit did not save the revised fields and reset moderation state.'
);
$oldReminderCount->execute([$editableId]);
expect_world_event(
  (int)$oldReminderCount->fetchColumn() === 0,
  'An event edit left stale reminder windows behind.'
);
expect_world_event(
  count(ben_world_event_map_list(
    $pdo,0,['south'=>40.9,'west'=>29.0,'north'=>41.1,'east'=>29.1]
  )) === 1,
  'An event returned to pending review remained visible on the public map.'
);
expect_world_event(
  ben_world_event_detail($pdo,$editableId,$attendeeThree)['status'] === 'pending',
  'An existing attendee could not read the revised event while awaiting review.'
);
$revisionNotice = $pdo->prepare(
  "SELECT COUNT(*) FROM notifications
   WHERE user_id=? AND type='world_event_status' AND target_type='world_event'
     AND target_id=?"
);
$revisionNotice->execute([$attendeeThree,$editableId]);
expect_world_event(
  (int)$revisionNotice->fetchColumn() === 1,
  'Existing attendees were not notified that an event was revised.'
);
ben_world_admin_set_event_status($pdo,$editableId,$reviewer,'active','Revised event approved.');
$oldReminderCount->execute([$editableId]);
expect_world_event(
  (int)$oldReminderCount->fetchColumn() === 4,
  'Reapproval did not schedule fresh reminder windows for organizer and attendee.'
);
expect_world_event(
  ben_world_event_detail($pdo,$editableId,$attendeeThree)['status'] === 'active',
  'The revised event did not return to active after moderation approval.'
);

// Category and viewport filters remain server-side and bounded.
expect_world_event(
  count(ben_world_event_map_list($pdo,0,[
    'south'=>40.9,'west'=>29.0,'north'=>41.0,'east'=>29.1,'category'=>'concert'
  ])) === 0,
  'The event category filter was ignored.'
);
expect_world_event_error(
  fn() => ben_world_event_map_list($pdo,0,['south'=>91,'west'=>29,'north'=>92,'east'=>30]),
  422,
  'Out-of-range map bounds were accepted.'
);

// Antimeridian-spanning viewports must include events on both sides of +/-180°.
$eastProposal = ben_world_event_create($pdo,$organizer,[
  'title'=>'Dateline east test','category'=>'other','location_name'=>'East point',
  'latitude'=>10,'longitude'=>179.6,'starts_at'=>$startsAt,'ends_at'=>$endsAt,
]);
$westProposal = ben_world_event_create($pdo,$organizer,[
  'title'=>'Dateline west test','category'=>'other','location_name'=>'West point',
  'latitude'=>10,'longitude'=>-179.6,'starts_at'=>$startsAt,'ends_at'=>$endsAt,
]);
ben_world_admin_set_event_status($pdo,$eastProposal,$reviewer,'active');
ben_world_admin_set_event_status($pdo,$westProposal,$reviewer,'active');
$wrapped = ben_world_event_map_list(
  $pdo,0,['south'=>9,'west'=>179,'north'=>11,'east'=>-179]
);
expect_world_event(
  count($wrapped) === 2,
  'Antimeridian viewport did not include events across the longitude wrap.'
);

// Bilateral block rules hide an organizer's events from either account.
$pdo->prepare('INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(?,?)')
  ->execute([$attendeeThree,$organizer]);
expect_world_event(
  count(ben_world_event_map_list(
    $pdo,$attendeeThree,['south'=>40.9,'west'=>29.0,'north'=>41.0,'east'=>29.1]
  )) === 0,
  'A blocked organizer event remained visible in the viewer map.'
);
expect_world_event_error(
  fn() => ben_world_event_rsvp($pdo,$proposalId,$attendeeThree,'going'),
  404,
  'A blocked viewer was allowed to RSVP.'
);
expect_world_event_error(
  fn() => ben_world_event_chat_list($pdo,$proposalId,$attendeeThree),
  403,
  'A blocked attendee retained access to event chat.'
);


$GLOBALS['world_event_test_user'] = $organizer;
try {
  ben_dispatch_world_routes($pdo,'world/events/'.$editableId.'/edit','POST',[],[
    'title'=>'Rota ile düzenlenen buluşma',
    'description'=>'API edit route test.',
    'category'=>'community',
    'location_name'=>'Kadıköy',
    'latitude'=>40.99,
    'longitude'=>29.03,
    'starts_at'=>$revisedStartsAt,
    'ends_at'=>$revisedEndsAt,
    'capacity'=>8,
    'status'=>'active',
  ]);
  throw new RuntimeException('World event edit route returned without a response.');
} catch (WorldEventRouteResponse $response) {
  expect_world_event(
    $response->status === 200 &&
    ($response->payload['ok'] ?? false) === true &&
    ($response->payload['status'] ?? '') === 'pending',
    'World event edit route did not force re-moderation.'
  );
}
$GLOBALS['world_event_test_user'] = 0;

// The organizer may cancel their own event; cancelled events leave public map discovery.
ben_world_event_cancel($pdo,$proposalId,$organizer,false);
expect_world_event(
  count(ben_world_event_map_list(
    $pdo,0,['south'=>40.9,'west'=>29.0,'north'=>41.0,'east'=>29.1]
  )) === 0,
  'A cancelled event remained on the public map.'
);

expect_world_event(
  ben_world_event_detail($pdo,$proposalId,$attendeeTwo)['status'] === 'cancelled',
  'A going attendee could not open the cancellation notification destination.'
);
expect_world_event_error(
  fn() => ben_world_event_detail($pdo,$proposalId,$attendeeThree),
  404,
  'A blocked attendee opened the cancelled event detail.'
);
$cancelNotification = $pdo->prepare(
  "SELECT COUNT(*) FROM notifications
   WHERE user_id=? AND type='world_event_cancelled'
     AND target_type='world_event' AND target_id=?"
);
$cancelNotification->execute([$attendeeTwo,$proposalId]);
expect_world_event(
  (int)$cancelNotification->fetchColumn() === 1,
  'Event cancellation did not notify a going attendee with an event destination.'
);
$cancelNotification->execute([$organizer,$proposalId]);
expect_world_event(
  (int)$cancelNotification->fetchColumn() === 1,
  'Event cancellation did not notify the organizer.'
);
$cancelNotification->execute([$attendeeThree,$proposalId]);
expect_world_event(
  (int)$cancelNotification->fetchColumn() === 0,
  'Event cancellation notified an attendee blocked by the organizer.'
);

$pendingReminderCount = $pdo->prepare(
  'SELECT COUNT(*) FROM world_event_reminders WHERE event_id=? AND delivered_at IS NULL'
);
$pendingReminderCount->execute([$proposalId]);
expect_world_event(
  (int)$pendingReminderCount->fetchColumn() === 0,
  'Cancelling an event did not clear its pending reminders.'
);

// Validation protects the map data and the moderator queue from malformed proposals.
expect_world_event_error(
  fn() => ben_world_event_create($pdo,$organizer,[
    'title'=>'Bad coordinate','category'=>'other','location_name'=>'Nowhere',
    'latitude'=>91,'longitude'=>29,'starts_at'=>$startsAt,'ends_at'=>$endsAt,
  ]),
  422,
  'An event with invalid coordinates was accepted.'
);
expect_world_event_error(
  fn() => ben_world_event_create($pdo,$organizer,[
    'title'=>'Bad category','category'=>'unlisted','location_name'=>'Nowhere',
    'latitude'=>41,'longitude'=>29,'starts_at'=>$startsAt,'ends_at'=>$endsAt,
  ]),
  422,
  'An unsupported event category was accepted.'
);
expect_world_event_error(
  fn() => ben_world_admin_set_event_status($pdo,$eastProposal,$reviewer,'published'),
  422,
  'An unsupported moderation decision was accepted.'
);

$pdo->prepare("UPDATE world_events SET starts_at=datetime('now','-1 minute') WHERE id=?")
  ->execute([$westProposal]);
expect_world_event_error(
  fn() => ben_world_admin_set_event_status($pdo,$westProposal,$reviewer,'active'),
  409,
  'An event whose start time has passed was published.'
);

echo "Public World Events moderation, viewport, spatial index, RSVP and privacy checks passed.\n";
