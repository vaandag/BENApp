<?php
declare(strict_types=1);

require_once __DIR__ . '/../trust/content_filter.php';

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
  ben_trust_moderation_check_text($body, 'direct message');

  // Keep account, block and persistence checks in the same transaction so a
  // stale pre-transaction block check cannot authorize a message after a block.
  $ownsTransaction = !$pdo->inTransaction();
  if ($ownsTransaction) $pdo->beginTransaction();

  try {
    $recipient = $pdo->prepare('SELECT username FROM users WHERE id=?');
    $recipient->execute([$receiverId]);
    if ($recipient->fetchColumn() === false) {
      throw new DomainException('Alıcı bulunamadı.', 404);
    }

    $sender = $pdo->prepare('SELECT username FROM users WHERE id=?');
    $sender->execute([$senderId]);
    $senderName = $sender->fetchColumn();
    if ($senderName === false) {
      throw new DomainException('Gönderen kullanıcı bulunamadı.', 404);
    }

    $blocked = $pdo->prepare(
      'SELECT 1 FROM user_blocks
       WHERE (blocker_id=? AND blocked_id=?) OR (blocker_id=? AND blocked_id=?)
       LIMIT 1'
    );
    $blocked->execute([$senderId, $receiverId, $receiverId, $senderId]);
    if ($blocked->fetchColumn()) {
      throw new DomainException('Bu kullanıcıyla mesajlaşma engellendi.', 403);
    }

    $insert = $pdo->prepare(
      'INSERT INTO messages(sender_id,receiver_id,body) VALUES(?,?,?)'
    );
    $insert->execute([$senderId, $receiverId, $body]);
    $messageId = (int)$pdo->lastInsertId();

    // Truncate by Unicode characters when possible; substr can split a UTF-8
    // sequence and make the notification response impossible to JSON-encode.
    $preview = preg_match('/^.{0,120}/us', $body, $previewMatch) === 1
      ? $previewMatch[0]
      : substr($body, 0, 120);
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

    if ($ownsTransaction) {
      $pdo->commit();
      if (function_exists('ben_notification_try_dispatch_inline')) {
        ben_notification_try_dispatch_inline($pdo, 1);
      }
    }
    return $messageId;
  } catch (Throwable $error) {
    if ($ownsTransaction && $pdo->inTransaction()) $pdo->rollBack();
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
function ben_list_messages(
  PDO $pdo,
  int $userId,
  ?int $otherUserId = null,
  ?int $beforeId = null,
  ?int $limit = null
): array {
  if ($userId <= 0) {
    throw new DomainException('Oturum gerekli.', 401);
  }
  if (($beforeId !== null && $beforeId <= 0) ||
      ($limit !== null && ($limit < 1 || $limit > 100))) {
    throw new DomainException('Mesaj sayfalama bilgisi geçersiz.', 422);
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
    // Older app versions omit pagination and retain the historical
    // full chronological response. New clients request bounded pages.
    if ($limit !== null || $beforeId !== null) {
      $sql = 'SELECT * FROM messages
              WHERE ((sender_id=? AND receiver_id=?)
                 OR (sender_id=? AND receiver_id=?))';
      $params = [$userId, $otherUserId, $otherUserId, $userId];
      if ($beforeId !== null) {
        $sql .= ' AND id < ?';
        $params[] = $beforeId;
      }
      $sql .= ' ORDER BY id DESC LIMIT ?';
      $params[] = $limit ?? 50;
      $statement = $pdo->prepare($sql);
      $statement->execute($params);
      return array_reverse($statement->fetchAll(PDO::FETCH_ASSOC));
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

  $ownsTransaction = !$pdo->inTransaction();
  if ($ownsTransaction) $pdo->beginTransaction();

  try {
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
         WHERE receiver_id=? AND sender_id=?
           AND is_read=0 AND deleted_at IS NULL'
      );
      $statement->execute([$userId, $otherUserId]);
      $markedMessages = $statement->rowCount();

      // Opening the conversation also clears its message alerts. Otherwise
      // the inbox says "read" while the global notification badge stays raised.
      $notifications = $pdo->prepare(
        "UPDATE notifications SET is_read=1
         WHERE user_id=? AND type='message' AND is_read=0
           AND actor_user_id=? AND target_type='user' AND target_id=?
           AND NOT EXISTS (
             SELECT 1 FROM user_blocks b
             WHERE (b.blocker_id=notifications.user_id
                    AND b.blocked_id=notifications.actor_user_id)
                OR (b.blocker_id=notifications.actor_user_id
                    AND b.blocked_id=notifications.user_id)
           )"
      );
      $notifications->execute([$userId, $otherUserId, $otherUserId]);

      if ($ownsTransaction) $pdo->commit();
      return $markedMessages;
    }

    $statement = $pdo->prepare(
      'UPDATE messages SET is_read=1
       WHERE receiver_id=? AND is_read=0 AND deleted_at IS NULL
         AND NOT EXISTS (
           SELECT 1 FROM user_blocks b
           WHERE (b.blocker_id=? AND b.blocked_id=messages.sender_id)
              OR (b.blocker_id=messages.sender_id AND b.blocked_id=?)
         )'
    );
    $statement->execute([$userId, $userId, $userId]);
    $markedMessages = $statement->rowCount();

    $notifications = $pdo->prepare(
      "UPDATE notifications SET is_read=1
       WHERE user_id=? AND type='message' AND is_read=0
         AND actor_user_id IS NOT NULL
         AND target_type='user' AND target_id=actor_user_id
         AND NOT EXISTS (
           SELECT 1 FROM user_blocks b
           WHERE (b.blocker_id=notifications.user_id
                  AND b.blocked_id=notifications.actor_user_id)
              OR (b.blocker_id=notifications.actor_user_id
                  AND b.blocked_id=notifications.user_id)
         )"
    );
    $notifications->execute([$userId]);

    if ($ownsTransaction) $pdo->commit();
    return $markedMessages;
  } catch (Throwable $error) {
    if ($ownsTransaction && $pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}
