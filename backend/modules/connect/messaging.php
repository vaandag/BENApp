<?php
declare(strict_types=1);

/**
 * Persist a direct message and create its recipient notification atomically.
 * The caller is responsible for authentication and rate limiting.
 */
function ben_send_message(PDO $pdo, int $senderId, int $receiverId, string $body): int {
  $body = trim($body);
  if ($senderId <= 0 || $receiverId <= 0 || $senderId === $receiverId ||
      $body === '' || strlen($body) > 5000) {
    throw new DomainException('Geçerli bir alıcı ve 1-5000 karakterlik mesaj gerekli.', 422);
  }

  $recipient = $pdo->prepare('SELECT username FROM users WHERE id=?');
  $recipient->execute([$receiverId]);
  if ($recipient->fetchColumn() === false) {
    throw new DomainException('Alıcı bulunamadı.', 404);
  }

  $blocked = $pdo->prepare(
    'SELECT 1 FROM user_blocks
     WHERE (blocker_id=? AND blocked_id=?) OR (blocker_id=? AND blocked_id=?)'
  );
  $blocked->execute([$senderId, $receiverId, $receiverId, $senderId]);
  if ($blocked->fetchColumn()) {
    throw new DomainException('Bu kullanıcıyla mesajlaşma engellendi.', 403);
  }

  $sender = $pdo->prepare('SELECT username FROM users WHERE id=?');
  $sender->execute([$senderId]);
  $senderName = $sender->fetchColumn();
  if ($senderName === false) {
    throw new DomainException('Gönderen kullanıcı bulunamadı.', 404);
  }

  $pdo->beginTransaction();
  try {
    $insert = $pdo->prepare(
      'INSERT INTO messages(sender_id,receiver_id,body) VALUES(?,?,?)'
    );
    $insert->execute([$senderId, $receiverId, $body]);
    $messageId = (int)$pdo->lastInsertId();

    $preview = substr($body, 0, 120);
    $notification = $pdo->prepare(
      'INSERT INTO notifications(
         user_id,type,text,target_type,target_id,actor_user_id
       ) VALUES(?,?,?,?,?,?)'
    );
    $notification->execute([
      $receiverId,
      'message',
      '@' . $senderName . ': ' . $preview,
      'user',
      $senderId,
      $senderId,
    ]);

    $pdo->commit();
    return $messageId;
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}

/**
 * List only messages the requesting account may still access.
 * The unscoped inbox path must not reveal a prior conversation after either
 * party blocks the other; the direct-conversation path returns a stable 403.
 *
 * @return array<int, array<string, mixed>>
 */
function ben_list_messages(PDO $pdo, int $userId, ?int $otherUserId = null): array {
  if ($userId <= 0) {
    throw new DomainException('Oturum gerekli.', 401);
  }

  if ($otherUserId !== null && $otherUserId > 0) {
    if ($otherUserId === $userId) {
      throw new DomainException('Kendinle mesajlaşma kaydı bulunamadı.', 422);
    }
    $blocked = $pdo->prepare(
      'SELECT 1 FROM user_blocks
       WHERE (blocker_id=? AND blocked_id=?)
          OR (blocker_id=? AND blocked_id=?)
       LIMIT 1'
    );
    $blocked->execute([$userId, $otherUserId, $otherUserId, $userId]);
    if ($blocked->fetchColumn()) {
      throw new DomainException('Bu kullanıcıyla mesajlaşma engellendi.', 403);
    }
    $statement = $pdo->prepare(
      'SELECT * FROM messages
       WHERE (sender_id=? AND receiver_id=?)
          OR (sender_id=? AND receiver_id=?)
       ORDER BY id'
    );
    $statement->execute([$userId, $otherUserId, $otherUserId, $userId]);
    return $statement->fetchAll(PDO::FETCH_ASSOC);
  }

  $statement = $pdo->prepare(
    'SELECT m.*
     FROM messages m
     WHERE (m.sender_id=? OR m.receiver_id=?)
       AND NOT EXISTS (
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=? AND b.blocked_id=
           CASE WHEN m.sender_id=? THEN m.receiver_id ELSE m.sender_id END)
            OR (b.blocked_id=? AND b.blocker_id=
           CASE WHEN m.sender_id=? THEN m.receiver_id ELSE m.sender_id END)
       )
     ORDER BY m.id'
  );
  $statement->execute([
    $userId, $userId,
    $userId, $userId, $userId, $userId,
  ]);
  return $statement->fetchAll(PDO::FETCH_ASSOC);
}

/**
 * Mark messages read without mutating a conversation hidden by Trust blocks.
 * Bulk read operations skip messages from either side of a blocked pair.
 */
function ben_mark_messages_read(
  PDO $pdo,
  int $userId,
  ?int $otherUserId = null
): int {
  if ($userId <= 0) {
    throw new DomainException('Oturum gerekli.', 401);
  }

  if ($otherUserId !== null) {
    if ($otherUserId <= 0 || $otherUserId === $userId) {
      throw new DomainException('Geçerli bir konuşma gerekli.', 422);
    }

    $blocked = $pdo->prepare(
      'SELECT 1 FROM user_blocks
       WHERE (blocker_id=? AND blocked_id=?)
          OR (blocker_id=? AND blocked_id=?)
       LIMIT 1'
    );
    $blocked->execute([$userId, $otherUserId, $otherUserId, $userId]);
    if ($blocked->fetchColumn()) {
      throw new DomainException('Bu kullanıcıyla mesajlaşma engellendi.', 403);
    }

    $statement = $pdo->prepare(
      'UPDATE messages SET is_read=1
       WHERE receiver_id=? AND sender_id=?'
    );
    $statement->execute([$userId, $otherUserId]);
    return $statement->rowCount();
  }

  $statement = $pdo->prepare(
    'UPDATE messages SET is_read=1
     WHERE receiver_id=?
       AND NOT EXISTS (
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=? AND b.blocked_id=messages.sender_id)
            OR (b.blocker_id=messages.sender_id AND b.blocked_id=?)
       )'
  );
  $statement->execute([$userId, $userId, $userId]);
  return $statement->rowCount();
}
