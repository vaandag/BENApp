<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../modules/social/clans.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
ben_migrate($pdo);

$user = $pdo->prepare(
  'INSERT INTO users(username,email,password_hash) VALUES(?,?,?)'
);
$user->execute(['clan-owner','clan-owner@example.test','hash']);
$ownerId = (int)$pdo->lastInsertId();
$user->execute(['clan-member','clan-member@example.test','hash']);
$memberId = (int)$pdo->lastInsertId();
$user->execute(['clan-pending','clan-pending@example.test','hash']);
$pendingId = (int)$pdo->lastInsertId();

$pdo->prepare(
  'INSERT INTO clans(owner_id,name,description,category,join_policy) VALUES(?,?,?,?,?)'
)->execute([
  $ownerId,
  'İstanbul Kaşifleri',
  'Şehri birlikte keşfediyoruz.',
  'Keşif',
  'approval',
]);
$clanId = (int)$pdo->lastInsertId();

$membership = $pdo->prepare(
  'INSERT INTO clan_members(clan_id,user_id,role,status) VALUES(?,?,?,?)'
);
$membership->execute([$clanId,$ownerId,'owner','active']);
$membership->execute([$clanId,$memberId,'member','active']);
$membership->execute([$clanId,$pendingId,'member','pending']);

$message = $pdo->prepare(
  'INSERT INTO clan_messages(clan_id,user_id,body) VALUES(?,?,?)'
);
$message->execute([$clanId,$ownerId,'İlk keşif buluşması yakında.']);
$message->execute([$clanId,$memberId,'Ben de katılıyorum.']);

$summary = ben_clan_summary($pdo, $clanId, $ownerId);
if ($summary['id'] !== $clanId ||
    $summary['owner_id'] !== $ownerId ||
    $summary['member_count'] !== 2 ||
    $summary['membership_status'] !== 'active' ||
    $summary['membership_role'] !== 'owner' ||
    $summary['pending_count'] !== 1 ||
    count($summary['members']) !== 2) {
  throw new RuntimeException('Clan summary did not return the expected ownership, membership and request data.');
}

$allForOwner = ben_clan_list($pdo, $ownerId);
if (count($allForOwner) !== 1 ||
    $allForOwner[0]['id'] !== $clanId ||
    $allForOwner[0]['membership_role'] !== 'owner') {
  throw new RuntimeException('Clan discovery did not return membership-aware owner data.');
}
$mineForPending = ben_clan_list($pdo, $pendingId, '', 'mine');
if (count($mineForPending) !== 1 ||
    $mineForPending[0]['membership_status'] !== 'pending') {
  throw new RuntimeException('My clans filter did not include a pending join request.');
}
$searchMiss = ben_clan_list($pdo, $ownerId, 'not-a-clan');
if ($searchMiss !== []) {
  throw new RuntimeException('Clan search returned an unrelated clan.');
}

$pendingSummary = ben_clan_summary($pdo, $clanId, $pendingId);
if ($pendingSummary['membership_status'] !== 'pending' ||
    $pendingSummary['membership_role'] !== 'member' ||
    $pendingSummary['pending_count'] !== 0) {
  throw new RuntimeException('Pending members must not receive manager-only request metadata.');
}

$ownerMembership = ben_clan_membership($pdo, $clanId, $ownerId);
$memberMembership = ben_clan_membership($pdo, $clanId, $memberId);
if ($ownerMembership === null ||
    $ownerMembership['role'] !== 'owner' ||
    $memberMembership === null ||
    $memberMembership['role'] !== 'member') {
  throw new RuntimeException('Clan membership roles were not persisted.');
}

$messageCount = $pdo->prepare('SELECT COUNT(*) FROM clan_messages WHERE clan_id=?');
$messageCount->execute([$clanId]);
if ((int)$messageCount->fetchColumn() !== 2) {
  throw new RuntimeException('Clan conversation records were not persisted.');
}

$index = $pdo->query(
  "SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_clan_messages_clan_id'"
)->fetchColumn();
if (!$index) {
  throw new RuntimeException('The clan message timeline index is missing.');
}

echo "Clan creation schema, membership roles, request visibility and message storage are consistent.\n";
