<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
class WorldEventRouteResponse extends RuntimeException {
  public function __construct(public array $payload) { parent::__construct('Captured BEN JSON response.'); }
}
function ben_optional_user_id(PDO $pdo): int { return 0; }
function ben_enforce_rate_limit(PDO $pdo, string $bucket, int $limit, int $windowSeconds): void {}
function ben_json(array $payload): void { throw new WorldEventRouteResponse($payload); }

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

$startsAt = gmdate('Y-m-d\TH:i:s\Z',time()+86400);
$endsAt = gmdate('Y-m-d\TH:i:s\Z',time()+90000);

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

// The organizer may cancel their own event; cancelled events leave public map discovery.
ben_world_event_cancel($pdo,$proposalId,$organizer,false);
expect_world_event(
  count(ben_world_event_map_list(
    $pdo,0,['south'=>40.9,'west'=>29.0,'north'=>41.0,'east'=>29.1]
  )) === 0,
  'A cancelled event remained on the public map.'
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
