<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/live_sessions.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE, PDO::FETCH_ASSOC);
ben_migrate($pdo);

$pdo->exec("INSERT INTO users(id,username,email,password_hash) VALUES
  (1,'host','host@example.test','hash'),
  (2,'viewer','viewer@example.test','hash')");
$pdo->exec("INSERT INTO lives(id,user_id,title,status,host_peer_id)
  VALUES(10,1,'BEN Live','live','host-peer')");
$pdo->exec("INSERT INTO live_peers(peer_id,live_id,user_id,role) VALUES
  ('host-peer',10,1,'host'),
  ('viewer-peer',10,2,'viewer')");

$insert = $pdo->prepare(
  'INSERT INTO live_signals(live_id,from_peer,to_peer,kind,payload) VALUES(?,?,?,?,?)'
);
$insert->execute([10,'host-peer','viewer-peer','offer',json_encode(['sdp'=>'offer-1'])]);
$firstId = (int)$pdo->lastInsertId();
$insert->execute([10,'host-peer','viewer-peer','candidate',json_encode(['candidate'=>'candidate-1'])]);
$secondId = (int)$pdo->lastInsertId();
$insert->execute([10,'viewer-peer','host-peer','answer',json_encode(['sdp'=>'answer-1'])]);
$hostSignalId = (int)$pdo->lastInsertId();

$firstRead = ben_get_live_signals($pdo,10,'viewer-peer',2,true);
$repeatRead = ben_get_live_signals($pdo,10,'viewer-peer',2,true);
$pendingCount = (int)$pdo->query('SELECT COUNT(*) FROM live_signals')->fetchColumn();
$checks = [
  'ack mode returns queued signals with decoded payloads' =>
    count($firstRead) === 2 &&
    (int)$firstRead[0]['id'] === $firstId &&
    ($firstRead[0]['payload']['sdp'] ?? '') === 'offer-1',
  'unacknowledged signals survive repeated reads' =>
    count($repeatRead) === 2 && $pendingCount === 3,
  'ack deletes only the selected signal addressed to this peer' =>
    ben_ack_live_signals($pdo,10,'viewer-peer',2,[$firstId]) === 1 &&
    (int)$pdo->query('SELECT COUNT(*) FROM live_signals')->fetchColumn() === 2,
  'ack is idempotent' =>
    ben_ack_live_signals($pdo,10,'viewer-peer',2,[$firstId]) === 0,
  'ack cannot delete signals addressed to another peer' =>
    ben_ack_live_signals($pdo,10,'viewer-peer',2,[$hostSignalId]) === 0,
];

$remaining = ben_get_live_signals($pdo,10,'viewer-peer',2,true);
$checks['remaining signal is redelivered until acknowledged'] =
  count($remaining) === 1 && (int)$remaining[0]['id'] === $secondId;
$checks['batch ack clears the remaining addressed signal'] =
  ben_ack_live_signals($pdo,10,'viewer-peer',2,[$secondId,$secondId]) === 1;

$insert->execute([10,'host-peer','viewer-peer','candidate',json_encode(['candidate'=>'legacy'])]);
$legacyId = (int)$pdo->lastInsertId();
$legacyRead = ben_get_live_signals($pdo,10,'viewer-peer',2,false);
$legacyLeft = (int)$pdo->query('SELECT COUNT(*) FROM live_signals WHERE id='.$legacyId)->fetchColumn();
$checks['legacy polling keeps its historical read-and-delete behavior'] =
  count($legacyRead) === 1 && (int)$legacyRead[0]['id'] === $legacyId && $legacyLeft === 0;

$unauthorizedRejected = false;
try {
  ben_ack_live_signals($pdo,10,'host-peer',2,[$hostSignalId]);
} catch (DomainException $error) {
  $unauthorizedRejected = (int)$error->getCode() === 403;
}
$tooManyRejected = false;
try {
  ben_ack_live_signals($pdo,10,'viewer-peer',2,range(1,101));
} catch (DomainException $error) {
  $tooManyRejected = (int)$error->getCode() === 422;
}
$checks['peer ownership is required to acknowledge signals'] = $unauthorizedRejected;
$checks['ack batches are capped at 100 IDs'] = $tooManyRejected;

foreach ($checks as $name => $passed) {
  if (!$passed) throw new RuntimeException("Live signal delivery test failed: $name");
}
echo "Live signaling is retained until peer-scoped acknowledgement; legacy reads remain compatible.\n";
