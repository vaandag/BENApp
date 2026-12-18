<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';
require __DIR__ . '/../public/lib/messaging.php';

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);
ben_migrate($pdo);

$user = $pdo->prepare('INSERT INTO users(username,email,password_hash) VALUES(?,?,?)');
$user->execute(['sender', 'sender@example.test', 'hash']);
$senderId = (int)$pdo->lastInsertId();
$user->execute(['receiver', 'receiver@example.test', 'hash']);
$receiverId = (int)$pdo->lastInsertId();

$messageId = ben_send_message($pdo, $senderId, $receiverId, 'Merhaba BEN!');
$message = $pdo->prepare('SELECT sender_id,receiver_id,body FROM messages WHERE id=?');
$message->execute([$messageId]);
$saved = $message->fetch(PDO::FETCH_ASSOC);

$notification = $pdo->prepare(
  'SELECT user_id,type,text,is_read,target_type,target_id,actor_user_id
   FROM notifications ORDER BY id DESC LIMIT 1'
);
$notification->execute();
$notice = $notification->fetch(PDO::FETCH_ASSOC);

$checks = [
  'message persisted with correct parties' =>
    (int)$saved['sender_id'] === $senderId &&
    (int)$saved['receiver_id'] === $receiverId &&
    $saved['body'] === 'Merhaba BEN!',
  'recipient notification created' =>
    (int)$notice['user_id'] === $receiverId &&
    $notice['type'] === 'message' &&
    str_starts_with($notice['text'], '@sender: Merhaba BEN!') &&
    (int)$notice['is_read'] === 0 &&
    $notice['target_type'] === 'user' &&
    (int)$notice['target_id'] === $senderId &&
    (int)$notice['actor_user_id'] === $senderId,
  'message and notification committed together' => !$pdo->inTransaction(),
];

$user->execute(['third', 'third@example.test', 'hash']);
$thirdId = (int)$pdo->lastInsertId();
$visibleMessageId = ben_send_message($pdo, $thirdId, $senderId, 'Visible unrelated conversation');

$pdo->prepare('INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(?,?)')
  ->execute([$receiverId, $senderId]);

$senderInbox = ben_list_messages($pdo, $senderId);
$receiverInbox = ben_list_messages($pdo, $receiverId);
$senderInboxIds = array_map(static fn(array $row): int => (int)$row['id'], $senderInbox);
$receiverInboxIds = array_map(static fn(array $row): int => (int)$row['id'], $receiverInbox);
$checks['unscoped inbox hides blocked conversation in both directions'] =
  !in_array($messageId, $senderInboxIds, true) &&
  !in_array($messageId, $receiverInboxIds, true) &&
  in_array($visibleMessageId, $senderInboxIds, true);
$explicitBlockedReadRejected = false;
try {
  ben_list_messages($pdo, $senderId, $receiverId);
} catch (DomainException $error) {
  $explicitBlockedReadRejected = (int)$error->getCode() === 403;
}
$checks['explicit blocked conversation read returns forbidden'] = $explicitBlockedReadRejected;

$explicitBlockedMarkRejected = false;
try {
  ben_mark_messages_read($pdo, $receiverId, $senderId);
} catch (DomainException $error) {
  $explicitBlockedMarkRejected = (int)$error->getCode() === 403;
}
$blockedMessageState = $pdo->prepare('SELECT is_read FROM messages WHERE id=?');
$blockedMessageState->execute([$messageId]);
$checks['blocked conversation cannot be marked read directly'] =
  $explicitBlockedMarkRejected && (int)$blockedMessageState->fetchColumn() === 0;

$visibleIncomingMessageId = ben_send_message(
  $pdo, $thirdId, $receiverId, 'Visible unblocked incoming message'
);
$directReadCount = ben_mark_messages_read($pdo, $receiverId, $thirdId);
$blockedMessageState->execute([$messageId]);
$visibleMessageState = $pdo->prepare('SELECT is_read FROM messages WHERE id=?');
$visibleMessageState->execute([$visibleIncomingMessageId]);
$visibleNoticeState = $pdo->prepare(
  "SELECT is_read FROM notifications
   WHERE user_id=? AND type='message' AND actor_user_id=?
   ORDER BY id DESC LIMIT 1"
);
$visibleNoticeState->execute([$receiverId, $thirdId]);
$checks['opening a conversation marks its messages and message alerts read together'] =
  $directReadCount === 1 &&
  (int)$blockedMessageState->fetchColumn() === 0 &&
  (int)$visibleMessageState->fetchColumn() === 1 &&
  (int)$visibleNoticeState->fetchColumn() === 1;

$bulkIncomingMessageId = ben_send_message(
  $pdo, $thirdId, $receiverId, 'Bulk-read incoming message'
);
$bulkReadCount = ben_mark_messages_read($pdo, $receiverId);
$visibleMessageState->execute([$bulkIncomingMessageId]);
$visibleNoticeState->execute([$receiverId, $thirdId]);
$checks['bulk read skips blocked senders and clears visible message alerts'] =
  $bulkReadCount === 1 &&
  (int)$blockedMessageState->fetchColumn() === 0 &&
  (int)$visibleMessageState->fetchColumn() === 1 &&
  (int)$visibleNoticeState->fetchColumn() === 1;

$blockedRejected = false;
try {
  ben_send_message($pdo, $senderId, $receiverId, 'Engeli aşmaya çalışma');
} catch (DomainException $error) {
  $blockedRejected = str_contains($error->getMessage(), 'Bu kullanıcıyla mesajlaşma engellendi.');
}

$invalidRejected = false;
try {
  ben_send_message($pdo, $senderId, $senderId, 'Kendime');
} catch (DomainException $error) {
  $invalidRejected = str_contains($error->getMessage(), 'Geçerli bir alıcı');
}

$checks['blocked pair cannot message'] = $blockedRejected;
$checks['self message rejected'] = $invalidRejected;

$beforeFailedSend = (int)$pdo->query('SELECT COUNT(*) FROM messages')->fetchColumn();
$pdo->exec(
  "CREATE TRIGGER fail_message_notification BEFORE INSERT ON notifications
   WHEN NEW.type='message'
   BEGIN SELECT RAISE(ABORT, 'forced notification failure'); END"
);
$notificationFailureRolledBack = false;
try {
  ben_send_message($pdo, $thirdId, $receiverId, 'This send must roll back');
} catch (PDOException $error) {
  $notificationFailureRolledBack = str_contains($error->getMessage(), 'forced notification failure');
}
$pdo->exec('DROP TRIGGER fail_message_notification');
$afterFailedSend = (int)$pdo->query('SELECT COUNT(*) FROM messages')->fetchColumn();
$checks['notification failure rolls back its message and releases transaction'] =
  $notificationFailureRolledBack &&
  $beforeFailedSend === $afterFailedSend &&
  !$pdo->inTransaction();

$unicodeBody = str_repeat('😀', 130);
$unicodeMessageId = ben_send_message($pdo, $thirdId, $receiverId, $unicodeBody);
$unicodeNotice = $pdo->query(
  "SELECT text FROM notifications WHERE type='message' ORDER BY id DESC LIMIT 1"
)->fetchColumn();
$unicodePreview = substr((string)$unicodeNotice, strlen('@third: '));
$unicodeCharacters = preg_match_all('/./us', $unicodePreview);
$checks['message notification previews preserve complete UTF-8 characters'] =
  $unicodeMessageId > 0 &&
  json_encode($unicodeNotice) !== false &&
  $unicodeCharacters === 120;

$count = (int)$pdo->query('SELECT COUNT(*) FROM messages')->fetchColumn();
$checks['rejected sends do not create messages'] = $count === 5;

// Cursor pages remain chronological, bounded and disjoint. Calls without
// pagination keep the historical full-history response for older app builds.
$conversationBefore = ben_list_messages($pdo, $receiverId, $thirdId);
$paginationIds = [];
for ($index = 1; $index <= 65; $index++) {
  $paginationIds[] = ben_send_message(
    $pdo,
    $thirdId,
    $receiverId,
    'Sayfalı mesaj '.$index
  );
}
$newestPage = ben_list_messages($pdo, $receiverId, $thirdId, null, 20);
$olderPage = ben_list_messages(
  $pdo,
  $receiverId,
  $thirdId,
  (int)$newestPage[0]['id'],
  20
);
$newestIds = array_map(static fn(array $row): int => (int)$row['id'], $newestPage);
$olderIds = array_map(static fn(array $row): int => (int)$row['id'], $olderPage);
$checks['message history returns latest bounded page in chronological order'] =
  count($newestPage) === 20 &&
  $newestIds[0] < $newestIds[19] &&
  $newestIds[19] === $paginationIds[64];
$checks['before_id returns an older non-overlapping chronological page'] =
  count($olderPage) === 20 &&
  $olderIds[0] < $olderIds[19] &&
  $olderIds[19] < $newestIds[0] &&
  count(array_intersect($olderIds, $newestIds)) === 0;
$legacyConversation = ben_list_messages($pdo, $receiverId, $thirdId);
$checks['legacy message calls without paging retain full conversation'] =
  count($legacyConversation) === count($conversationBefore) + 65 &&
  (int)$legacyConversation[0]['id'] === (int)$conversationBefore[0]['id'] &&
  (int)$legacyConversation[count($legacyConversation) - 1]['id'] === $paginationIds[64];
$badCursorRejected = false;
try {
  ben_list_messages($pdo, $receiverId, $thirdId, 0, 20);
} catch (DomainException $error) {
  $badCursorRejected = (int)$error->getCode() === 422;
}
$badLimitRejected = false;
try {
  ben_list_messages($pdo, $receiverId, $thirdId, null, 101);
} catch (DomainException $error) {
  $badLimitRejected = (int)$error->getCode() === 422;
}
$checks['invalid message cursor and page limits are rejected'] =
  $badCursorRejected && $badLimitRejected;

foreach ($checks as $name => $passed) {
  if (!$passed) throw new RuntimeException("Messaging test failed: $name");
}
echo "Direct messages create recipient notifications and respect block rules.\n";
