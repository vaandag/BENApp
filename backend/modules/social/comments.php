<?php
declare(strict_types=1);

require_once __DIR__ . '/../trust/content_filter.php';

/**
 * Toggle a user's like on a comment after re-checking access to both the
 * parent memory and comment author. Comment reactions are account-scoped.
 *
 * @return array{active:bool,count:int}
 */
function ben_toggle_comment_like(PDO $pdo, int $commentId, int $userId): array {
  if ($commentId <= 0 || $userId <= 0) {
    throw new DomainException('Geçerli yorum ve kullanıcı gerekli.', 422);
  }

  $visible = $pdo->prepare(
    "SELECT c.id,c.memory_id,c.user_id AS comment_owner_id,m.user_id AS memory_owner_id
     FROM comments c
     JOIN memories m ON m.id=c.memory_id
     WHERE c.id=?
       AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)
       AND (m.privacy='public' OR m.user_id=? OR
         (m.privacy='followers' AND EXISTS(
           SELECT 1 FROM follows f
           WHERE f.follower_id=? AND f.following_id=m.user_id
         )))
       AND NOT EXISTS(
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=? AND b.blocked_id=c.user_id)
            OR (b.blocker_id=c.user_id AND b.blocked_id=?)
       )
       AND NOT EXISTS(
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=? AND b.blocked_id=m.user_id)
            OR (b.blocker_id=m.user_id AND b.blocked_id=?)
       )"
  );
  $visible->execute([
    $commentId,
    $userId,
    $userId,
    $userId,
    $userId,
    $userId,
    $userId,
  ]);
  $comment = $visible->fetch(PDO::FETCH_ASSOC);
  if (!$comment) {
    throw new DomainException('Yorum bulunamadı veya beğeni yetkin yok.', 404);
  }

  $ownsTransaction = !$pdo->inTransaction();
  if ($ownsTransaction) $pdo->beginTransaction();
  try {
    $existing = $pdo->prepare(
      'SELECT 1 FROM comment_likes WHERE comment_id=? AND user_id=?'
    );
    $existing->execute([$commentId, $userId]);

    if ($existing->fetchColumn()) {
      $pdo->prepare(
        'DELETE FROM comment_likes WHERE comment_id=? AND user_id=?'
      )->execute([$commentId, $userId]);
      $active = false;
    } else {
      $pdo->prepare(
        'INSERT INTO comment_likes(comment_id,user_id) VALUES(?,?)'
      )->execute([$commentId, $userId]);
      $active = true;

      $commentOwnerId = (int)$comment['comment_owner_id'];
      if ($commentOwnerId > 0 && $commentOwnerId !== $userId) {
        $who = $pdo->prepare('SELECT username FROM users WHERE id=?');
        $who->execute([$userId]);
        $username = (string)$who->fetchColumn();
        $pdo->prepare(
          'INSERT INTO notifications(
             user_id,type,text,target_type,target_id,actor_user_id,target_comment_id
           ) VALUES(?,?,?,?,?,?,?)'
        )->execute([
          $commentOwnerId,
          'comment_like',
          $username . ' yorumunu beğendi.',
          'memory',
          (int)$comment['memory_id'],
          $userId,
          $commentId,
        ]);
      }
    }

    $count = $pdo->prepare(
      'SELECT COUNT(*) FROM comment_likes WHERE comment_id=?'
    );
    $count->execute([$commentId]);
    $result = ['active' => $active, 'count' => (int)$count->fetchColumn()];

    if ($ownsTransaction) {
      $pdo->commit();
      if (function_exists('ben_notification_try_dispatch_inline')) {
        ben_notification_try_dispatch_inline($pdo, 1);
      }
    }
    return $result;
  } catch (Throwable $error) {
    if ($ownsTransaction && $pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}


/**
 * Create a top-level comment or a single-level reply.
 * Replies must target a top-level comment on the same visible memory.
 */
function ben_create_comment(PDO $pdo, int $memoryId, int $userId, string $body, ?int $parentCommentId = null): int {
  $body = trim($body);
  if ($memoryId <= 0 || $userId <= 0 || $body === '' || strlen($body) > 5000) {
    throw new DomainException('Geçerli bir anı ve 1-5000 karakterlik yorum gerekli.', 422);
  }
  ben_trust_moderation_check_text($body, 'comment');

  $memoryQuery = $pdo->prepare(
    "SELECT m.user_id FROM memories m
     WHERE m.id=?
       AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)
       AND (m.privacy='public' OR m.user_id=? OR
         (m.privacy='followers' AND EXISTS(
           SELECT 1 FROM follows f WHERE f.follower_id=? AND f.following_id=m.user_id
         )))
       AND NOT EXISTS(
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=? AND b.blocked_id=m.user_id)
            OR (b.blocker_id=m.user_id AND b.blocked_id=?)
       )"
  );
  $memoryQuery->execute([$memoryId, $userId, $userId, $userId, $userId]);
  $memoryOwnerId = (int)$memoryQuery->fetchColumn();
  if ($memoryOwnerId <= 0) {
    throw new DomainException('Anı bulunamadı veya yorum yapma yetkin yok.', 404);
  }

  $notificationTarget = $memoryOwnerId;
  if ($parentCommentId !== null) {
    if ($parentCommentId <= 0) {
      throw new DomainException('Yanıtlanacak yorum geçersiz.', 422);
    }
    $parentQuery = $pdo->prepare(
      'SELECT user_id FROM comments WHERE id=? AND memory_id=? AND parent_comment_id IS NULL'
    );
    $parentQuery->execute([$parentCommentId, $memoryId]);
    $parentOwnerId = (int)$parentQuery->fetchColumn();
    if ($parentOwnerId <= 0) {
      throw new DomainException('Yanıtlanacak ana yorum bulunamadı.', 404);
    }
    $blocked = $pdo->prepare(
      'SELECT 1 FROM user_blocks WHERE (blocker_id=? AND blocked_id=?) OR (blocker_id=? AND blocked_id=?)'
    );
    $blocked->execute([$userId, $parentOwnerId, $parentOwnerId, $userId]);
    if ($blocked->fetchColumn()) {
      throw new DomainException('Engelleme nedeniyle bu yoruma yanıt veremezsin.', 403);
    }
    $notificationTarget = $parentOwnerId;
  }

  $ownsTransaction = !$pdo->inTransaction();
  if ($ownsTransaction) $pdo->beginTransaction();
  try {
    $insert = $pdo->prepare('INSERT INTO comments(memory_id,user_id,parent_comment_id,body) VALUES(?,?,?,?)');
    $insert->execute([$memoryId, $userId, $parentCommentId, $body]);
    $commentId = (int)$pdo->lastInsertId();

    if ($notificationTarget > 0 && $notificationTarget !== $userId) {
      $who = $pdo->prepare('SELECT username FROM users WHERE id=?');
      $who->execute([$userId]);
      $username = (string)$who->fetchColumn();
      $isReply = $parentCommentId !== null;
      $text = $isReply
        ? '@' . $username . ' yorumuna yanıt verdi.'
        : '@' . $username . ' anına yorum yaptı.';
      $pdo->prepare(
        'INSERT INTO notifications(
           user_id,type,text,target_type,target_id,actor_user_id,target_comment_id
         ) VALUES(?,?,?,?,?,?,?)'
      )->execute([
        $notificationTarget,
        $isReply ? 'comment_reply' : 'comment',
        $text,
        'memory',
        $memoryId,
        $userId,
        $commentId,
      ]);
    }

    if ($ownsTransaction) {
      $pdo->commit();
      if (function_exists('ben_notification_try_dispatch_inline')) {
        ben_notification_try_dispatch_inline($pdo, 1);
      }
    }
    return $commentId;
  } catch (Throwable $error) {
    if ($ownsTransaction && $pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}
