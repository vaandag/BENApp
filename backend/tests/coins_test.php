<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/coins.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);
$insert = $pdo->prepare('INSERT INTO users(username,email,password_hash,coins) VALUES(?,?,?,?)');
$insert->execute(['sender','sender@example.test','hash',200]);
$sender = (int)$pdo->lastInsertId();
$insert->execute(['recipient','recipient@example.test','hash',25]);
$recipient = (int)$pdo->lastInsertId();

ben_send_coin_gift($pdo, $sender, $recipient, 50);
$balances = $pdo->prepare('SELECT coins FROM users WHERE id=?');
$balances->execute([$sender]);
$senderAfter = (int)$balances->fetchColumn();
$balances->execute([$recipient]);
$recipientAfter = (int)$balances->fetchColumn();
$txCount = (int)$pdo->query('SELECT COUNT(*) FROM coin_transactions')->fetchColumn();

$coinRequestKey = 'coin-gift-test-request-0001';
ben_send_coin_gift($pdo, $sender, $recipient, 10, $coinRequestKey);
ben_send_coin_gift($pdo, $sender, $recipient, 10, $coinRequestKey);
$balances = $pdo->prepare('SELECT coins FROM users WHERE id=?');
$balances->execute([$sender]);
$senderAfterIdempotentCoinGift = (int)$balances->fetchColumn();
$balances->execute([$recipient]);
$recipientAfterIdempotentCoinGift = (int)$balances->fetchColumn();
$txCountAfterIdempotentCoinGift = (int)$pdo->query('SELECT COUNT(*) FROM coin_transactions')->fetchColumn();
$coinKeyConflictRejected = false;
try { ben_send_coin_gift($pdo, $sender, $recipient, 11, $coinRequestKey); }
catch (DomainException $error) { $coinKeyConflictRejected = (int)$error->getCode() === 409; }

$insufficientRejected = false;
try { ben_send_coin_gift($pdo, $sender, $recipient, 999); }
catch (DomainException $error) { $insufficientRejected = (int)$error->getCode() === 422; }
$missingRejected = false;
try { ben_send_coin_gift($pdo, $sender, 9999, 1); }
catch (DomainException $error) { $missingRejected = (int)$error->getCode() === 404; }
$selfRejected = false;
try { ben_send_coin_gift($pdo, $sender, $sender, 1); }
catch (DomainException $error) { $selfRejected = (int)$error->getCode() === 422; }

$txCountAfterFailures = (int)$pdo->query('SELECT COUNT(*) FROM coin_transactions')->fetchColumn();
$balances->execute([$sender]);
$senderAfterFailures = (int)$balances->fetchColumn();
$balances->execute([$recipient]);
$recipientAfterFailures = (int)$balances->fetchColumn();

// Create a live room hosted by the recipient and register the sender as a viewer.
$hostPeer = 'host-peer-test';
$live = $pdo->prepare("INSERT INTO lives(user_id,title,place,status,host_peer_id) VALUES(?,?,?,'live',?)");
$live->execute([$recipient, 'Test live', 'Test location', $hostPeer]);
$liveId = (int)$pdo->lastInsertId();
$peer = $pdo->prepare("INSERT INTO live_peers(peer_id,live_id,user_id,role) VALUES(?,?,?,'viewer')");
$peer->execute(['sender-peer-test', $liveId, $sender]);

$liveGiftRequestKey = 'live-gift-test-request-0001';
$liveGift = ben_send_live_gift($pdo, $sender, $liveId, 'rose', $liveGiftRequestKey, 3);
$liveGiftRetry = ben_send_live_gift($pdo, $sender, $liveId, 'rose', $liveGiftRequestKey, 3);
$liveGiftKeyConflictRejected = false;
try { ben_send_live_gift($pdo, $sender, $liveId, 'star', $liveGiftRequestKey, 3); }
catch (DomainException $error) { $liveGiftKeyConflictRejected = (int)$error->getCode() === 409; }
$liveGiftQuantityConflictRejected = false;
try { ben_send_live_gift($pdo, $sender, $liveId, 'rose', $liveGiftRequestKey, 2); }
catch (DomainException $error) { $liveGiftQuantityConflictRejected = (int)$error->getCode() === 409; }
$invalidQuantityRejected = false;
try { ben_send_live_gift($pdo, $sender, $liveId, 'rose', null, 100); }
catch (DomainException $error) { $invalidQuantityRejected = (int)$error->getCode() === 422; }
$excessiveTotalRejected = false;
try { ben_send_live_gift($pdo, $sender, $liveId, 'galaxy', null, 99); }
catch (DomainException $error) { $excessiveTotalRejected = (int)$error->getCode() === 422; }
$catalog = ben_live_gift_catalog();
$catalogKeys = array_column($catalog, 'key');
$catalogHasNewTiers = in_array('rocket', $catalogKeys, true) && in_array('galaxy', $catalogKeys, true);
$liveGiftCount = (int)$pdo->query('SELECT COUNT(*) FROM live_gifts')->fetchColumn();
$liveGiftLedgerCount = (int)$pdo->query("SELECT COUNT(*) FROM coin_transactions WHERE type='live_gift'")->fetchColumn();
$liveGiftNotificationCount = (int)$pdo->query("SELECT COUNT(*) FROM notifications WHERE type='live_gift'")->fetchColumn();
$creatorEarningCount = (int)$pdo->query('SELECT COUNT(*) FROM creator_earnings_ledger')->fetchColumn();
$creatorEarningRow = $pdo->query('SELECT * FROM creator_earnings_ledger ORDER BY id DESC LIMIT 1')->fetch(PDO::FETCH_ASSOC);
$creatorEarnings = ben_get_creator_earnings($pdo, $recipient);
$balances->execute([$sender]);
$senderAfterLiveGift = (int)$balances->fetchColumn();
$balances->execute([$recipient]);
$recipientAfterLiveGift = (int)$balances->fetchColumn();
$liveGiftRow = $pdo->query("SELECT live_id,sender_id,receiver_id,gift_key,amount,quantity FROM live_gifts ORDER BY id DESC LIMIT 1")->fetch(PDO::FETCH_ASSOC);
$liveGiftTransaction = $pdo->query("SELECT from_user,to_user,amount,type FROM coin_transactions WHERE type='live_gift' ORDER BY id DESC LIMIT 1")->fetch(PDO::FETCH_ASSOC);
$liveGiftNotification = $pdo->query("SELECT user_id,target_type,target_id,actor_user_id FROM notifications WHERE type='live_gift' ORDER BY id DESC LIMIT 1")->fetch(PDO::FETCH_ASSOC);

$checks = [
  'successful transfer debits and credits the right accounts' =>
    $senderAfter === 150 && $recipientAfter === 75,
  'successful transfer creates one ledger row' => $txCount === 1,
  'insufficient balance rejected without partial transfer' => $insufficientRejected,
  'missing recipient rejected without partial transfer' => $missingRejected,
  'self transfer rejected' => $selfRejected,
  'same coin gift idempotency key charges exactly once' =>
    $senderAfterIdempotentCoinGift === 140 &&
    $recipientAfterIdempotentCoinGift === 85 &&
    $txCountAfterIdempotentCoinGift === 2,
  'coin gift idempotency key rejects a different payload' => $coinKeyConflictRejected,
  'failed transfers do not write ledger rows' => $txCountAfterFailures === 2,
  'failed transfers leave balances untouched' =>
    $senderAfterFailures === 140 && $recipientAfterFailures === 85,
  'live gift debits the viewer and creates creator reward exactly once on retry' =>
    $senderAfterLiveGift === 110 && $recipientAfterLiveGift === 85 &&
    ($liveGift['amount'] ?? 0) === 30 && ($liveGift['unit_amount'] ?? 0) === 10 &&
    ($liveGift['quantity'] ?? 0) === 3 && ($liveGift['sender_balance'] ?? -1) === 110 &&
    ($liveGiftRetry['sender_balance'] ?? -1) === 110 &&
    $liveGiftCount === 1 && $liveGiftLedgerCount === 1 &&
    $liveGiftNotificationCount === 1 && $creatorEarningCount === 1,
  'live gift idempotency key rejects a different gift payload' =>
    $liveGiftKeyConflictRejected,
  'live gift idempotency key rejects a different quantity' =>
    $liveGiftQuantityConflictRejected,
  'live gift quantity is bounded' => $invalidQuantityRejected,
  'live gift total debit is bounded' => $excessiveTotalRejected,
  'server gift catalogue includes more than the starter gifts' => $catalogHasNewTiers,
  'live gift event stores the room and participants' =>
    (int)$liveGiftRow['live_id'] === $liveId &&
    (int)$liveGiftRow['sender_id'] === $sender &&
    (int)$liveGiftRow['receiver_id'] === $recipient &&
    $liveGiftRow['gift_key'] === 'rose' && (int)$liveGiftRow['amount'] === 30 &&
    (int)$liveGiftRow['quantity'] === 3,
  'live gift creates a ledger transaction' =>
    (int)$liveGiftTransaction['from_user'] === $sender &&
    (int)$liveGiftTransaction['to_user'] === $recipient &&
    (int)$liveGiftTransaction['amount'] === 30 &&
    $liveGiftTransaction['type'] === 'live_gift',
  'live gift records creator reward coins without crediting spendable wallet' =>
    (int)$creatorEarningRow['creator_user_id'] === $recipient &&
    (int)$creatorEarningRow['sender_user_id'] === $sender &&
    (int)$creatorEarningRow['live_id'] === $liveId &&
    $creatorEarningRow['gift_key'] === 'rose' &&
    (int)$creatorEarningRow['quantity'] === 3 &&
    (int)$creatorEarningRow['gross_coin_amount'] === 30 &&
    $creatorEarningRow['status'] === 'pending' &&
    $recipientAfterLiveGift === 85,
  'creator earnings summary is coin-denominated and not withdrawable' =>
    $creatorEarnings['gift_count'] === 1 &&
    $creatorEarnings['total_gift_coins'] === 30 &&
    $creatorEarnings['pending_gift_coins'] === 30 &&
    $creatorEarnings['settled_gift_coins'] === 0 &&
    $creatorEarnings['legacy_gift_coins'] === 0 &&
    $creatorEarnings['withdrawable_amount'] === 0 &&
    $creatorEarnings['cash_payout_enabled'] === false &&
    count($creatorEarnings['items']) === 1,
  'live gift notifies the host with a live destination' =>
    (int)$liveGiftNotification['user_id'] === $recipient &&
    $liveGiftNotification['target_type'] === 'live' &&
    (int)$liveGiftNotification['target_id'] === $liveId &&
    (int)$liveGiftNotification['actor_user_id'] === $sender,
];
$wallet = ben_get_coin_wallet($pdo, $sender);
$packagesBefore = getenv('BEN_COIN_PRODUCTS_JSON');
putenv('BEN_COIN_PRODUCTS_JSON=[{"product_id":"ben_coins_100","coins":100},{"product_id":"ben_coins_500","coins":500},{"product_id":"ben_coins_100","coins":999999}]');
$coinPackages = ben_coin_package_catalog();
if ($packagesBefore === false) {
  putenv('BEN_COIN_PRODUCTS_JSON');
} else {
  putenv('BEN_COIN_PRODUCTS_JSON=' . $packagesBefore);
}
$checks['wallet reads only the authenticated account balance and history'] =
  $wallet['available_coins'] === 110 &&
  count($wallet['transactions']) === 3 &&
  $wallet['purchases'] === [];
$checks['coin product catalog validates and deduplicates server configuration'] =
  count($coinPackages) === 2 &&
  $coinPackages[0]['product_id'] === 'ben_coins_100' &&
  $coinPackages[0]['coins'] === 100 &&
  $coinPackages[1]['product_id'] === 'ben_coins_500' &&
  $coinPackages[1]['coins'] === 500;

foreach ($checks as $name => $passed) {
  if (!$passed) throw new RuntimeException("Coin gift test failed: $name");
}
echo "Coin gifts, wallet and store package catalog are atomic, logged and validated.\n";
