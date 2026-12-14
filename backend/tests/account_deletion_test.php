<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/account_deletion.php';

function expect_true(bool $condition, string $message): void {
  if (!$condition) {
    throw new RuntimeException($message);
  }
}

function row_count(PDO $pdo, string $table, string $where = '1=1', array $params = []): int {
  $statement = $pdo->prepare("SELECT COUNT(*) FROM \"$table\" WHERE $where");
  $statement->execute($params);
  return (int)$statement->fetchColumn();
}

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
ben_migrate($pdo);

$users = $pdo->prepare('INSERT INTO users(id,username,email,password_hash) VALUES(?,?,?,?)');
foreach ([
  [1, 'deleted', 'deleted@example.test'],
  [2, 'other', 'other@example.test'],
  [3, 'unrelated', 'unrelated@example.test'],
] as [$id,$username,$email]) {
  $users->execute([$id,$username,$email,password_hash('pass', PASSWORD_DEFAULT)]);
}

$pdo->exec("INSERT INTO memories(id,user_id,title,body) VALUES
  (11,1,'Deleted memory','owned by deleted account'),
  (22,2,'Other memory','must remain')");

$pdo->exec("INSERT INTO comments(id,memory_id,user_id,body) VALUES
  (101,11,1,'owned comment'),
  (102,11,2,'comment on deleted memory'),
  (202,22,2,'unrelated comment')");

$pdo->exec("INSERT INTO memory_likes(memory_id,user_id) VALUES
  (11,2),(22,1),(22,3)");
$pdo->exec("INSERT INTO comment_likes(comment_id,user_id) VALUES
  (101,2),(102,3),(202,1),(202,3)");
$pdo->exec("INSERT INTO memory_saves(memory_id,user_id) VALUES
  (11,2),(22,1),(22,3)");

$pdo->exec("INSERT INTO lives(id,user_id,title) VALUES
  (31,1,'Deleted live'),(32,2,'Other live')");
$pdo->exec("INSERT INTO live_peers(peer_id,live_id,user_id,role) VALUES
  ('deleted-host',31,1,'host'),
  ('other-viewer',31,2,'viewer'),
  ('other-host',32,2,'host')");
$pdo->exec("INSERT INTO live_signals(live_id,from_peer,to_peer,kind,payload) VALUES
  (31,'other-viewer','deleted-host','candidate','{}'),
  (32,'other-host','unrelated-peer','candidate','{}')");

$pdo->exec("INSERT INTO messages(sender_id,receiver_id,body) VALUES
  (1,2,'outbound'),
  (2,1,'inbound'),
  (2,3,'keep')");
$pdo->exec("INSERT INTO follows(follower_id,following_id) VALUES
  (1,2),(2,1),(2,3)");
$pdo->exec("INSERT INTO notifications(user_id,type,text) VALUES
  (1,'test','delete inbox'),(2,'test','keep inbox')");

$pdo->exec("INSERT INTO notifications(
  user_id,type,text,target_type,target_id,actor_user_id,target_comment_id
) VALUES
  (2,'like','deleted actor','memory',22,1,NULL),
  (3,'comment','deleted memory','memory',11,2,102),
  (3,'follow','deleted user','user',1,2,NULL),
  (3,'comment','unrelated','memory',22,2,202)");

$pdo->exec("INSERT INTO live_chat_messages(live_id,user_id,body) VALUES
  (31,1,'deleted host chat'),
  (31,2,'chat in deleted live'),
  (32,1,'deleted viewer chat'),
  (32,2,'keep chat')");

$pdo->exec("INSERT INTO live_gifts(live_id,sender_id,receiver_id,gift_key,amount) VALUES
  (31,1,2,'rose',10),
  (31,2,1,'star',25),
  (32,1,3,'rose',10),
  (32,2,3,'diamond',100)");

$pdo->exec("INSERT INTO creator_earnings_ledger(
  live_gift_id,creator_user_id,sender_user_id,live_id,gift_key,quantity,gross_coin_amount
)
SELECT id,receiver_id,sender_id,live_id,gift_key,quantity,amount FROM live_gifts");

$pdo->exec("INSERT INTO notification_devices(user_id,device_id,platform,label) VALUES
  (1,'deleted-device-identifier','ios','Deleted iPhone'),
  (2,'other-device-identifier','android','Other Android')");

$pdo->exec("INSERT INTO user_privacy_settings(user_id,searchable) VALUES
  (1,0),(2,1)");

$pdo->exec("INSERT INTO password_recovery_codes(user_id,code_hash,expires_at) VALUES
  (1,'deleted-code-hash',datetime('now','+1 hour')),
  (2,'other-code-hash',datetime('now','+1 hour'))");

$pdo->exec("INSERT INTO admin_announcements(admin_user_id,audience,target_user_id,title,body) VALUES
  (1,'all',NULL,'Deleted admin announcement','Remove with admin account'),
  (2,'user',1,'Targeted at deleted user','Remove with target account'),
  (2,'user',2,'Other user announcement','Keep')");

$pdo->exec("INSERT INTO clans(id,owner_id,name,category) VALUES
  (51,1,'Deleted clan','Genel'),
  (52,2,'Other clan','Keşif')");
$pdo->exec("INSERT INTO clan_members(clan_id,user_id,role,status) VALUES
  (51,1,'owner','active'),
  (51,2,'member','active'),
  (52,2,'owner','active'),
  (52,1,'member','active')");
$pdo->exec("INSERT INTO clan_messages(clan_id,user_id,body) VALUES
  (51,1,'deleted owner message'),
  (51,2,'message in deleted clan'),
  (52,1,'deleted member message'),
  (52,2,'keep clan message')");

$pdo->exec("INSERT INTO clan_events(
  id,clan_id,created_by,title,location_name,latitude,longitude,starts_at,ends_at
) VALUES
  (61,51,1,'Deleted clan walk','Galata',41.025,28.974,datetime('now','+2 hours'),datetime('now','+4 hours')),
  (62,52,2,'Other clan walk','Moda',40.984,29.025,datetime('now','+2 hours'),datetime('now','+4 hours')),
  (63,52,1,'Deleted creator walk','Kadikoy',40.99,29.03,datetime('now','+2 hours'),datetime('now','+4 hours'))");
$pdo->exec("INSERT INTO clan_event_attendees(event_id,clan_id,user_id,status) VALUES
  (61,51,1,'going'),
  (61,51,2,'going'),
  (62,52,1,'going'),
  (62,52,2,'going'),
  (63,52,2,'going')");
$pdo->exec("INSERT INTO clan_missions(
  id,clan_id,created_by,title,target_count,ends_at
) VALUES
  (71,51,1,'Deleted clan mission',3,datetime('now','+7 days')),
  (72,52,2,'Other clan mission',3,datetime('now','+7 days')),
  (73,52,1,'Deleted creator mission',3,datetime('now','+7 days'))");
$pdo->exec("INSERT INTO clan_mission_contributions(mission_id,clan_id,user_id) VALUES
  (71,51,1),
  (72,52,1),
  (72,52,2),
  (73,52,2)");

$pdo->exec("INSERT INTO regional_messages(room_id,user_id,body) VALUES
  (1,1,'delete regional'),(1,2,'keep regional')");
$pdo->exec("INSERT INTO coin_transactions(from_user,to_user,amount,type) VALUES
  (1,2,5,'gift'),(2,3,7,'gift')");
$pdo->exec("INSERT INTO coin_purchases(
  user_id,store,product_id,provider_transaction_id,purchase_token_hash,coin_amount
) VALUES
  (1,'apple','ben_coins_100','apple-tx-deleted','deleted-token-hash',100),
  (2,'google','ben_coins_500','google-tx-other','other-token-hash',500)");
$pdo->exec("INSERT INTO coin_ledger(
  user_id,amount,entry_type,reference_type,reference_id,idempotency_key
) VALUES
  (1,100,'purchase','coin_purchase',1,'purchase-ledger-deleted'),
  (2,500,'purchase','coin_purchase',2,'purchase-ledger-other')");
$pdo->exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES
  (1,2),(2,1)");
$pdo->exec("INSERT INTO sessions(token,user_id,expires_at) VALUES
  ('deleted-session',1,datetime('now','+1 day')),
  ('other-session',2,datetime('now','+1 day'))");

$reports = $pdo->prepare(
  'INSERT INTO content_reports(reporter_id,target_type,target_id,reason) VALUES(?,?,?,?)'
);
foreach ([
  [1,'user',2,'other'],
  [2,'user',1,'other'],
  [3,'memory',11,'other'],
  [3,'comment',101,'other'],
  [3,'comment',102,'other'],
  [3,'live',31,'other'],
  [3,'user',2,'other'],
] as $report) {
  $reports->execute($report);
}

$pdo->exec("UPDATE content_reports
  SET status='resolved',reviewed_by=1,reviewed_at=CURRENT_TIMESTAMP
  WHERE reporter_id=3 AND target_type='user' AND target_id=2");

$root = sys_get_temp_dir() . '/ben_account_delete_' . bin2hex(random_bytes(5));
$avatars = $root . '/avatars';
$media = $root . '/media';
mkdir($avatars, 0775, true);
mkdir($media, 0775, true);
file_put_contents($avatars . '/u_1_avatar.jpg', 'avatar');
file_put_contents($avatars . '/u_2_avatar.jpg', 'keep');
file_put_contents($media . '/u_1_memory.jpg', 'media');
file_put_contents($media . '/u_2_memory.jpg', 'keep');

try {
  ben_delete_account_data($pdo, 1, $avatars, $media);

  expect_true(row_count($pdo,'users','id=1') === 0, 'Deleted account remains.');
  expect_true(row_count($pdo,'users','id=2') === 1, 'Unrelated account was removed.');
  expect_true(row_count($pdo,'memories','user_id=1') === 0, 'Owned memories remain.');
  expect_true(row_count($pdo,'memories','id=22') === 1, 'Unrelated memory was removed.');
  expect_true(row_count($pdo,'comments','user_id=1 OR memory_id=11') === 0, 'Owned comments or comments on owned memories remain.');
  expect_true(row_count($pdo,'comments','id=202') === 1, 'Unrelated comment was removed.');
  expect_true(row_count($pdo,'comment_likes','comment_id IN (101,102) OR user_id=1') === 0, 'Comment reactions tied to the deleted account remain.');
  expect_true(row_count($pdo,'comment_likes','comment_id=202 AND user_id=3') === 1, 'Unrelated comment reaction was removed.');
  expect_true(row_count($pdo,'memory_likes','user_id=1 OR memory_id=11') === 0, 'Like records remain.');
  expect_true(row_count($pdo,'memory_saves','user_id=1 OR memory_id=11') === 0, 'Save records remain.');
  expect_true(row_count($pdo,'messages','sender_id=1 OR receiver_id=1') === 0, 'Direct messages remain.');
  expect_true(row_count($pdo,'messages','sender_id=2 AND receiver_id=3') === 1, 'Unrelated messages were removed.');
  expect_true(row_count($pdo,'follows','follower_id=1 OR following_id=1') === 0, 'Follow records remain.');
  expect_true(row_count($pdo,'notifications','user_id=1') === 0, 'Account inbox notifications remain.');
  expect_true(row_count($pdo,'notifications','user_id=2') === 1, 'Unrelated notifications were removed.');
  expect_true(row_count($pdo,'notifications','actor_user_id=1 OR (target_type=\'user\' AND target_id=1) OR (target_type=\'memory\' AND target_id=11) OR target_comment_id IN (101,102) OR (target_type=\'live\' AND target_id=31)') === 0, 'Notifications still reference the deleted account or its content.');
  expect_true(row_count($pdo,'notifications','user_id=3') === 1, 'Unrelated recipient notifications were removed.');
  expect_true(row_count($pdo,'live_chat_messages','user_id=1 OR live_id=31') === 0, 'Live chat messages tied to the deleted account remain.');
  expect_true(row_count($pdo,'live_chat_messages','user_id=2 AND live_id=32') === 1, 'Unrelated live chat message was removed.');
  expect_true(row_count($pdo,'live_gifts','sender_id=1 OR receiver_id=1 OR live_id=31') === 0, 'Live gift records tied to the deleted account remain.');
  expect_true(row_count($pdo,'live_gifts','live_id=32 AND sender_id=2 AND receiver_id=3') === 1, 'Unrelated live gift was removed.');
  expect_true(row_count($pdo,'creator_earnings_ledger','creator_user_id=1 OR sender_user_id=1 OR live_id=31') === 0, 'Creator reward records tied to deleted account or live remain.');
  expect_true(row_count($pdo,'creator_earnings_ledger','live_id=32 AND creator_user_id=3 AND sender_user_id=2') === 1, 'Unrelated creator reward record was removed.');
  expect_true(row_count($pdo,'notification_devices','user_id=1') === 0, 'Deleted account device registrations remain.');
  expect_true(row_count($pdo,'notification_devices','user_id=2') === 1, 'Another account device registration was removed.');
  expect_true(row_count($pdo,'user_privacy_settings','user_id=1') === 0, 'Deleted account privacy settings remain.');
  expect_true(row_count($pdo,'user_privacy_settings','user_id=2') === 1, 'Another account privacy settings were removed.');
  expect_true(row_count($pdo,'password_recovery_codes','user_id=1') === 0, 'Deleted account password recovery record remains.');
  expect_true(row_count($pdo,'password_recovery_codes','user_id=2') === 1, 'Another account password recovery record was removed.');
  expect_true(row_count($pdo,'admin_announcements','admin_user_id=1 OR target_user_id=1') === 0, 'Admin announcements still reference the deleted account.');
  expect_true(row_count($pdo,'admin_announcements','admin_user_id=2 AND target_user_id=2') === 1, 'Unrelated admin announcement was removed.');
  $reviewer = $pdo->query("SELECT reviewed_by FROM content_reports WHERE reporter_id=3 AND target_type='user' AND target_id=2")->fetchColumn();
  expect_true($reviewer === null, 'A retained moderation report still references the deleted reviewer.');
  expect_true(row_count($pdo,'clans','owner_id=1 OR id=51') === 0, 'Clans owned by the deleted account remain.');
  expect_true(row_count($pdo,'clans','id=52 AND owner_id=2') === 1, 'Another account clan was removed.');
  expect_true(row_count($pdo,'clan_members','user_id=1 OR clan_id=51') === 0, 'Deleted account clan memberships remain.');
  expect_true(row_count($pdo,'clan_members','clan_id=52 AND user_id=2') === 1, 'Unrelated clan membership was removed.');
  expect_true(row_count($pdo,'clan_messages','user_id=1 OR clan_id=51') === 0, 'Deleted account clan messages remain.');
  expect_true(row_count($pdo,'clan_messages','clan_id=52 AND user_id=2') === 1, 'Unrelated clan message was removed.');
  expect_true(row_count($pdo,'clan_events','id=61 OR id=63') === 0, 'Events owned by deleted clan or created by deleted account remain.');
  expect_true(row_count($pdo,'clan_events','id=62 AND created_by=2') === 1, 'Unrelated clan event was removed.');
  expect_true(row_count($pdo,'clan_event_attendees','user_id=1 OR event_id IN (61,63)') === 0, 'Event attendance tied to deleted account or event remains.');
  expect_true(row_count($pdo,'clan_event_attendees','event_id=62 AND user_id=2') === 1, 'Unrelated event attendee was removed.');
  expect_true(row_count($pdo,'clan_missions','id=71 OR id=73') === 0, 'Missions owned by deleted clan or created by deleted account remain.');
  expect_true(row_count($pdo,'clan_missions','id=72 AND created_by=2') === 1, 'Unrelated clan mission was removed.');
  expect_true(row_count($pdo,'clan_mission_contributions','user_id=1 OR mission_id IN (71,73)') === 0, 'Mission contributions tied to deleted account or mission remain.');
  expect_true(row_count($pdo,'clan_mission_contributions','mission_id=72 AND user_id=2') === 1, 'Unrelated mission contribution was removed.');

  expect_true(row_count($pdo,'regional_messages','user_id=1') === 0, 'Regional messages remain.');
  expect_true(row_count($pdo,'regional_messages','user_id=2') === 1, 'Unrelated regional messages were removed.');
  expect_true(row_count($pdo,'lives','user_id=1') === 0, 'Owned live sessions remain.');
  expect_true(row_count($pdo,'live_peers',"peer_id='deleted-host' OR peer_id='other-viewer'") === 0, 'Live peers for owned live remain.');
  expect_true(row_count($pdo,'live_signals','live_id=31') === 0, 'Live signaling records remain.');
  expect_true(row_count($pdo,'live_signals','live_id=32') === 1, 'Unrelated live signaling was removed.');
  expect_true(row_count($pdo,'coin_transactions','from_user=1 OR to_user=1') === 0, 'Coin transactions remain.');
  expect_true(row_count($pdo,'coin_purchases','user_id=1') === 0, 'Deleted account coin purchases remain.');
  expect_true(row_count($pdo,'coin_purchases','user_id=2') === 1, 'Another account coin purchase was removed.');
  expect_true(row_count($pdo,'coin_ledger','user_id=1') === 0, 'Deleted account coin ledger rows remain.');
  expect_true(row_count($pdo,'coin_ledger','user_id=2') === 1, 'Another account coin ledger row was removed.');
  expect_true(row_count($pdo,'user_blocks','blocker_id=1 OR blocked_id=1') === 0, 'Block records remain.');
  expect_true(row_count($pdo,'sessions','user_id=1') === 0, 'Sessions remain.');
  expect_true(row_count($pdo,'sessions','user_id=2') === 1, 'Unrelated sessions were removed.');
  expect_true(row_count($pdo,'content_reports',"target_id=11 OR (target_type='user' AND target_id=1) OR reporter_id=1") === 0, 'Reports about deleted account content or filed by the account remain.');
  expect_true(row_count($pdo,'content_reports','reporter_id=3 AND target_type=\'user\' AND target_id=2') === 1, 'Unrelated moderation report was removed.');
  expect_true(!is_file($avatars . '/u_1_avatar.jpg'), 'Account avatar file remains.');
  expect_true(!is_file($media . '/u_1_memory.jpg'), 'Account media file remains.');
  expect_true(is_file($avatars . '/u_2_avatar.jpg'), 'Another account avatar file was removed.');
  expect_true(is_file($media . '/u_2_memory.jpg'), 'Another account media file was removed.');
} finally {
  foreach ([$avatars, $media, $root] as $directory) {
    foreach (glob($directory . '/*') ?: [] as $file) {
      if (is_file($file)) @unlink($file);
    }
    if (is_dir($directory)) @rmdir($directory);
  }
}

echo "Account deletion removes owned records and files while preserving unrelated accounts.\n";
