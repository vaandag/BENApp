<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/live_chat.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
ben_migrate($pdo);

$pdo->exec("INSERT INTO users(id,username,email,password_hash) VALUES
  (1,'host','host@example.test','hash'),
  (2,'viewer','viewer@example.test','hash'),
  (3,'blocked','blocked@example.test','hash')");
$pdo->exec("INSERT INTO lives(id,user_id,title,status) VALUES
  (10,1,'BEN Live','live'),
  (11,1,'Ended live','ended')");
$pdo->exec("INSERT INTO live_peers(peer_id,live_id,user_id,role) VALUES
  ('host-peer',10,1,'host'),
  ('viewer-peer',10,2,'viewer'),
  ('blocked-peer',10,3,'viewer')");
$pdo->exec("INSERT INTO live_chat_messages(live_id,user_id,body) VALUES
  (10,1,'Merhaba'),
  (10,3,'Engelli kullanıcı mesajı')");
$pdo->exec("INSERT INTO live_gifts(live_id,sender_id,receiver_id,gift_key,amount,quantity) VALUES
  (10,2,1,'rose',30,3),
  (10,3,1,'star',25,1)");

$chat = ben_get_live_chat($pdo, 10, 2);
if (count($chat['messages']) !== 2 || count($chat['gifts']) !== 2 ||
    (int)$chat['host_user_id'] !== 1 ||
    (int)$chat['gifts'][0]['quantity'] !== 3 ||
    (int)$chat['gifts'][0]['amount'] !== 30) {
  throw new RuntimeException('Active participant could not load live chat and gifts.');
}

$pdo->exec('INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(2,3)');
$filtered = ben_get_live_chat($pdo, 10, 2);
if (count($filtered['messages']) !== 1 || count($filtered['gifts']) !== 1) {
  throw new RuntimeException('Blocked users leaked into live chat or gifts.');
}

$created = ben_create_live_chat_message($pdo, 10, 2, '  Yeni yorum  ');
if ($created['body'] !== 'Yeni yorum' || (int)$created['user_id'] !== 2) {
  throw new RuntimeException('Live comment was not normalized and persisted.');
}

foreach (['', str_repeat('a', 301), "bad\x01text"] as $invalid) {
  $rejected = false;
  try { ben_create_live_chat_message($pdo, 10, 2, $invalid); }
  catch (DomainException $error) { $rejected = (int)$error->getCode() === 422; }
  if (!$rejected) throw new RuntimeException('Invalid live comment was accepted.');
}

$notJoined = false;
try { ben_create_live_chat_message($pdo, 10, 4, 'Not joined'); }
catch (DomainException $error) { $notJoined = (int)$error->getCode() === 403; }
if (!$notJoined) throw new RuntimeException('A non-participant was allowed to comment.');

$ended = false;
try { ben_create_live_chat_message($pdo, 11, 2, 'Ended'); }
catch (DomainException $error) { $ended = (int)$error->getCode() === 403 || (int)$error->getCode() === 422; }
if (!$ended) throw new RuntimeException('An ended room accepted a comment.');

$pdo->exec('INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(1,2)');
$blockedRead = false;
try { ben_get_live_chat($pdo, 10, 2); }
catch (DomainException $error) { $blockedRead = (int)$error->getCode() === 403; }
if (!$blockedRead) {
  throw new RuntimeException('A previously joined viewer still read chat after the host blocked them.');
}
$blockedWrite = false;
try { ben_create_live_chat_message($pdo, 10, 2, 'Blocked after joining'); }
catch (DomainException $error) { $blockedWrite = (int)$error->getCode() === 403; }
if (!$blockedWrite) {
  throw new RuntimeException('A previously joined viewer still posted after the host blocked them.');
}

echo "Live chat reads, writes, block filtering and participant checks passed.\n";
