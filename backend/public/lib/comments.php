<?php
declare(strict_types=1);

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
    "SELECT c.id,c.user_id AS comment_owner_id,m.user_id AS memory_owner_id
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
          'INSERT INTO notifications(user_id,type,text) VALUES(?,?,?)'
        )->execute([
          $commentOwnerId,
          'comment_like',
          $username . ' yorumunu beğendi.',
        ]);
      }
    }

    $count = $pdo->prepare(
      'SELECT COUNT(*) FROM comment_likes WHERE comment_id=?'
    );
    $count->execute([$commentId]);
    $result = ['active' => $active, 'count' => (int)$count->fetchColumn()];

    if ($ownsTransaction) $pdo->commit();
    return $result;
  } catch (Throwable $error) {
    if ($ownsTransaction && $pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}
