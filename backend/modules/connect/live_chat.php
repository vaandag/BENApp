<?php
declare(strict_types=1);

require_once __DIR__ . '/../trust/content_filter.php';

/**
 * Read a live room's recent chat and gifts for an authenticated participant.
 * The caller is responsible for rate limiting.
 */
function ben_get_live_chat(PDO $pdo, int $liveId, int $userId): array {
  if ($liveId <= 0 || $userId <= 0) {
    throw new DomainException('Geçerli canlı yayın ve kullanıcı gerekli.', 422);
  }

  $room = $pdo->prepare("SELECT user_id FROM lives WHERE id=? AND status='live'");
  $room->execute([$liveId]);
  $hostUserId = (int)$room->fetchColumn();
  if ($hostUserId <= 0) {
    throw new DomainException('Canlı yayın sona ermiş.', 404);
  }

  $hostBlock = $pdo->prepare(
    'SELECT 1 FROM user_blocks
     WHERE (blocker_id=? AND blocked_id=?)
        OR (blocker_id=? AND blocked_id=?)
     LIMIT 1'
  );
  $hostBlock->execute([$userId, $hostUserId, $hostUserId, $userId]);
  if ($hostBlock->fetchColumn()) {
    throw new DomainException('Engelleme nedeniyle canlı sohbete erişilemiyor.', 403);
  }

  $peer = $pdo->prepare(
    "SELECT 1 FROM live_peers WHERE live_id=? AND user_id=?
     AND last_seen_at > datetime('now','-90 seconds') LIMIT 1"
  );
  $peer->execute([$liveId, $userId]);
  if (!$peer->fetchColumn()) {
    throw new DomainException('Sohbeti görmek için canlı yayına katılmalısın.', 403);
  }

  $messages = $pdo->prepare(
    "SELECT c.id,c.body,c.created_at,c.user_id,u.username,u.avatar_url
     FROM live_chat_messages c JOIN users u ON u.id=c.user_id
     WHERE c.live_id=?
       AND NOT EXISTS (SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=? AND b.blocked_id=c.user_id)
            OR (b.blocker_id=c.user_id AND b.blocked_id=?))
     ORDER BY c.id DESC LIMIT 40"
  );
  $messages->execute([$liveId, $userId, $userId]);

  $gifts = $pdo->prepare(
    "SELECT g.id,g.gift_key,g.amount,g.quantity,g.created_at,g.sender_id,u.username
     FROM live_gifts g JOIN users u ON u.id=g.sender_id
     WHERE g.live_id=?
       AND NOT EXISTS (SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=? AND b.blocked_id=g.sender_id)
            OR (b.blocker_id=g.sender_id AND b.blocked_id=?))
     ORDER BY g.id DESC LIMIT 12"
  );
  $gifts->execute([$liveId, $userId, $userId]);

  return [
    'messages' => array_reverse($messages->fetchAll(PDO::FETCH_ASSOC)),
    'gifts' => array_reverse($gifts->fetchAll(PDO::FETCH_ASSOC)),
    'host_user_id' => $hostUserId,
  ];
}

/**
 * Persist a chat message only for a user with a fresh peer in the live room.
 * The caller is responsible for rate limiting.
 */
function ben_create_live_chat_message(PDO $pdo, int $liveId, int $userId, string $body): array {
  $body = trim($body);
  if ($liveId <= 0 || $userId <= 0) {
    throw new DomainException('Geçerli canlı yayın ve kullanıcı gerekli.', 422);
  }
  if ($body === '' || strlen($body) > 300 ||
      preg_match('/[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]/', $body)) {
    throw new DomainException('Canlı yorumu 1-300 karakter olmalı.', 422);
  }
  ben_trust_moderation_check_text($body, 'live chat');

  $active = $pdo->prepare(
    "SELECT 1 FROM live_peers p JOIN lives l ON l.id=p.live_id
     WHERE p.live_id=? AND p.user_id=? AND l.status='live'
       AND p.last_seen_at > datetime('now','-90 seconds')
       AND NOT EXISTS (
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=p.user_id AND b.blocked_id=l.user_id)
            OR (b.blocker_id=l.user_id AND b.blocked_id=p.user_id)
       )
     LIMIT 1"
  );
  $active->execute([$liveId, $userId]);
  if (!$active->fetchColumn()) {
    throw new DomainException('Yorum yapmak için canlı yayına katılmalısın.', 403);
  }

  $insert = $pdo->prepare(
    'INSERT INTO live_chat_messages(live_id,user_id,body) VALUES(?,?,?)'
  );
  $insert->execute([$liveId, $userId, $body]);
  $messageId = (int)$pdo->lastInsertId();

  $row = $pdo->prepare(
    'SELECT c.id,c.body,c.created_at,c.user_id,u.username,u.avatar_url
     FROM live_chat_messages c JOIN users u ON u.id=c.user_id WHERE c.id=?'
  );
  $row->execute([$messageId]);
  $message = $row->fetch(PDO::FETCH_ASSOC);
  if (!$message) {
    throw new RuntimeException('Canlı yorumu kaydedildi ancak okunamadı.');
  }
  return $message;
}
