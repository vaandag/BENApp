<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/world/region_service.php';
require __DIR__ . '/../modules/world/growth.php';
require __DIR__ . '/../modules/memories/collections.php';

function growth_expect(bool $condition, string $message): void {
  if (!$condition) throw new RuntimeException($message);
}

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
$pdo->exec('PRAGMA foreign_keys = ON');
ben_migrate($pdo);

$user = $pdo->prepare('INSERT INTO users(id,username,email,password_hash) VALUES(?,?,?,?)');
$user->execute([1,'growth-owner','growth-owner@example.test','hash']);
$user->execute([2,'growth-follower','growth-follower@example.test','hash']);
$user->execute([3,'growth-outsider','growth-outsider@example.test','hash']);

$now = gmdate('Y-m-d H:i:s');
$today = gmdate('Y-m-d');

// Seed cached reverse-geocoding results. Tests never call a public geocoder.
$pdo->prepare(
  'INSERT INTO world_region_cache(lat_bucket,lng_bucket,region,country) VALUES(?,?,?,?)'
)->execute([4101,2898,'Beylikdüzü','TR']);
$pdo->prepare(
  'INSERT INTO world_region_cache(lat_bucket,lng_bucket,region,country) VALUES(?,?,?,?)'
)->execute([4130,2890,'Esenyurt','TR']);

$memory = $pdo->prepare(
  "INSERT INTO memories(user_id,title,body,lat,lng,privacy,entry_format,post_type,created_at)
   VALUES(?,?,?,?,?,?,?,?,?)"
);
$memory->execute([1,'Public local memory','',41.0082,28.9784,'public','post','memory',$now]);
$memory->execute([2,'Private memory','',41.0083,28.9785,'private','post','memory',$now]);
$memory->execute([3,'Public outside region','',41.8,29.8,'public','post','memory',$now]);

// Public regional discovery is bounded, honors visibility, and records a region
// visit without storing a trail of device coordinates.
$feed = ben_world_growth_region_feed($pdo,1,['lat'=>41.0082,'lng'=>28.9784]);
growth_expect($feed['region']==='Beylikdüzü' && $feed['country']==='TR','Region label did not resolve from its cache.');
growth_expect(count($feed['memories'])===1 && (int)$feed['memories'][0]['user_id']===1,'Regional memory feed leaked private or out-of-region content.');
growth_expect((int)$feed['memory_count']===1,'Regional memory count is incorrect.');
growth_expect((int)$feed['visit_count']===1,'First region visit was not counted.');
$secondFeed = ben_world_growth_region_feed($pdo,1,['lat'=>41.30,'lng'=>28.90]);
growth_expect($secondFeed['region']==='Esenyurt','Second cached region did not resolve.');
$visitCount = (int)$pdo->query('SELECT COUNT(*) FROM world_region_visits WHERE user_id=1')->fetchColumn();
growth_expect($visitCount===2,'Distinct region visits were not persisted once per region.');

// Following a region is account-scoped and idempotent.
ben_world_growth_follow_region($pdo,1,['region'=>'Beylikdüzü','country'=>'TR'],true);
ben_world_growth_follow_region($pdo,1,['region'=>'Beylikdüzü','country'=>'TR'],true);
growth_expect((int)$pdo->query('SELECT COUNT(*) FROM world_region_follows WHERE user_id=1')->fetchColumn()===1,'Region follow created duplicates.');
ben_world_growth_follow_region($pdo,1,['region'=>'Beylikdüzü','country'=>'TR'],false);
growth_expect((int)$pdo->query('SELECT COUNT(*) FROM world_region_follows WHERE user_id=1')->fetchColumn()===0,'Region unfollow did not remove the follow.');

// Saved/followed places are idempotent, validated and private to each account.
$placeA = [
  'name'=>'Sahil Parkı',
  'display_name'=>'Sahil Parkı, Beylikdüzü, İstanbul, Türkiye',
  'category'=>'park',
  'lat'=>41.0082,
  'lng'=>28.9784,
];
ben_world_growth_save_place($pdo,1,$placeA,'world_place_saves');
ben_world_growth_save_place($pdo,1,$placeA,'world_place_saves');
ben_world_growth_save_place($pdo,1,$placeA,'world_place_follows');
growth_expect(count(ben_world_growth_place_list($pdo,1,'world_place_saves'))===1,'Repeated place save created duplicates.');
growth_expect(ben_world_growth_place_list($pdo,2,'world_place_saves')===[],'Saved places leaked between users.');
$followFeed = ben_world_growth_followed_places_feed($pdo,1);
growth_expect(count($followFeed)===1,'Following a place did not surface its nearby public memory.');
growth_expect(($followFeed[0]['place_name']??'')==='Sahil Parkı','Followed-place feed lost its place context.');
growth_expect(!array_key_exists('lat',$followFeed[0]) && !array_key_exists('lng',$followFeed[0]),'Followed-place feed exposed precise memory coordinates.');
growth_expect(ben_world_growth_followed_places_feed($pdo,2)===[],'Followed-place feed leaked across accounts.');

// A new public, locationed memory notifies each non-blocked follower of the
// nearest matching place once. The notification trigger queues FCM delivery
// for active device tokens without including precise coordinates in the text.
ben_world_growth_save_place($pdo,2,$placeA,'world_place_follows');
ben_world_growth_save_place($pdo,3,$placeA,'world_place_follows');
$pdo->prepare('INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(3,1)')
  ->execute();
$pdo->prepare(
  "INSERT INTO notification_devices(
    user_id,device_id,platform,label,push_token,enabled
  ) VALUES(?,?,?,?,?,1)"
)->execute([
  2,
  'growth-fcm-installation-0002',
  'android',
  'Growth test device',
  'fcm-growth-test-token-0123456789abcdef',
]);
$memory->execute([
  1,'New followed-place memory','',41.00825,28.97845,
  'public','post','memory',$now,
]);
$followedPlaceMemoryId = (int)$pdo->lastInsertId();
$createdPlaceNotifications = ben_world_growth_notify_followed_place_memory(
  $pdo,$followedPlaceMemoryId
);
growth_expect($createdPlaceNotifications===1,'A new public place memory did not notify its eligible follower exactly once.');
$placeNotificationQuery = $pdo->prepare(
  "SELECT id,text,target_type,target_id,actor_user_id
   FROM notifications
   WHERE user_id=2 AND type='place_memory' AND target_id=?"
);
$placeNotificationQuery->execute([$followedPlaceMemoryId]);
$placeNotification = $placeNotificationQuery->fetch(PDO::FETCH_ASSOC);
growth_expect(is_array($placeNotification),'Followed-place notification was not created for the follower.');
growth_expect(($placeNotification['target_type']??'')==='memory' &&
  (int)($placeNotification['target_id']??0)===$followedPlaceMemoryId &&
  (int)($placeNotification['actor_user_id']??0)===1,
  'Followed-place notification lost its memory destination or actor.');
growth_expect(str_contains((string)$placeNotification['text'],'Sahil Parkı') &&
  !str_contains((string)$placeNotification['text'],'41.00825') &&
  !str_contains((string)$placeNotification['text'],'28.97845'),
  'Followed-place notification did not use place context safely.');
growth_expect((int)$pdo->query(
  "SELECT COUNT(*) FROM notifications WHERE user_id=1 AND type='place_memory' AND target_id=".$followedPlaceMemoryId
)->fetchColumn()===0,'The memory owner received their own place-follow notification.');
growth_expect((int)$pdo->query(
  "SELECT COUNT(*) FROM notifications WHERE user_id=3 AND type='place_memory' AND target_id=".$followedPlaceMemoryId
)->fetchColumn()===0,'A blocked account received a followed-place notification.');
growth_expect((int)$pdo->query(
  "SELECT COUNT(*) FROM notification_push_outbox WHERE notification_id=".(int)$placeNotification['id']." AND status='pending'"
)->fetchColumn()===1,'A followed-place push notification was not queued for the active device.');
growth_expect(ben_world_growth_notify_followed_place_memory(
  $pdo,$followedPlaceMemoryId
)===0,'Retrying the same memory created a duplicate place notification.');
growth_expect((int)$pdo->query(
  "SELECT COUNT(*) FROM notifications WHERE user_id=2 AND type='place_memory' AND target_id=".$followedPlaceMemoryId
)->fetchColumn()===1,'Idempotent place notification handling created duplicates.');
$privateMemoryId = (int)$pdo->query(
  "SELECT id FROM memories WHERE user_id=2 AND privacy='private' ORDER BY id LIMIT 1"
)->fetchColumn();
growth_expect(ben_world_growth_notify_followed_place_memory(
  $pdo,$privateMemoryId
)===0,'A private memory generated followed-place notifications.');

$placeKey = ben_world_growth_place_list($pdo,1,'world_place_saves')[0]['place_key'];
ben_world_growth_remove_place($pdo,1,'world_place_saves',$placeKey);
growth_expect(ben_world_growth_place_list($pdo,1,'world_place_saves')===[],'Saved place removal failed.');

// Public collection visibility only exposes explicitly public collections and
// only public, non-expired posts owned by that collection owner.
$collection = ben_collection_create($pdo,1,['name'=>'İstanbul rotam','description'=>'Sevdiğim yerler']);
$collectionId = (int)$collection['id'];
ben_collection_add_memory($pdo,1,$collectionId,'1');
$shareSlug = bin2hex(random_bytes(12));
$pdo->prepare(
  'UPDATE memory_collections SET is_public=1,share_slug=? WHERE id=? AND user_id=?'
)->execute([$shareSlug,$collectionId,1]);
$publicCollections = ben_world_growth_public_collections($pdo,24);
growth_expect(count($publicCollections)===1 && (int)$publicCollections[0]['id']===$collectionId,'Public collection discovery did not include the shared list.');
growth_expect((int)$publicCollections[0]['item_count']===1,'Public collection item count is incorrect.');

// Daily discovery tasks are derived from persisted actions and grant XP once.
$tasks = ben_world_growth_tasks($pdo,1);
$taskMap = [];
foreach ($tasks['tasks'] as $task) $taskMap[$task['key']] = $task;
growth_expect(count($taskMap)===4,'Unexpected daily discovery task set.');
growth_expect($taskMap['local_memory']['completed']===true,'Location memory task did not complete.');
growth_expect($taskMap['two_regions']['completed']===true,'Two-region task did not complete.');
growth_expect($taskMap['place_collector']['completed']===false,'Removed saved place should not count toward place task.');
growth_expect($taskMap['public_curator']['completed']===true,'Public collection task did not complete.');
$again = ben_world_growth_tasks($pdo,1);
growth_expect((int)$pdo->query('SELECT COUNT(*) FROM world_discovery_task_completions WHERE user_id=1')->fetchColumn()===3,'Repeated task reads duplicated XP awards.');
growth_expect($again['tasks'][0]['claimed']===true,'Completed task did not remain claimed.');

// Analytics accepts only a fixed event vocabulary and strips identifying or
// arbitrary properties before writing the product event.
ben_world_growth_track_event($pdo,1,[
  'event_name'=>'map_open',
  'session_id'=>'session-12345678',
  'platform'=>'android',
  'properties'=>[
    'surface'=>'world',
    'region'=>'Beylikdüzü',
    'email'=>'private@example.test',
    'lat'=>41.0082,
    'custom_blob'=>'must-not-be-stored',
  ],
]);
$analyticsRow = $pdo->query('SELECT * FROM ben_product_analytics WHERE user_id=1')->fetch();
$safe = json_decode((string)$analyticsRow['properties_json'],true);
growth_expect(($safe['surface']??null)==='world' && ($safe['region']??null)==='Beylikdüzü','Allowed analytics properties were dropped.');
growth_expect(!isset($safe['email']) && !isset($safe['lat']) && !isset($safe['custom_blob']),'Analytics persisted identifying or precise-location properties.');
$metrics = ben_world_growth_metrics($pdo,30);
growth_expect((int)$metrics['summary']['events']===1 && (int)$metrics['summary']['active_users']===1,'Growth metrics did not aggregate the event correctly.');

$invalidRejected = false;
try {
  ben_world_growth_track_event($pdo,1,['event_name'=>'track_exact_gps','properties'=>[]]);
} catch (DomainException $error) {
  $invalidRejected = (int)$error->getCode()===422;
}
growth_expect($invalidRejected,'Unsupported analytics event was accepted.');

echo "BEN World growth region feeds, place saves, public collections, daily tasks and privacy-safe analytics passed.\n";
