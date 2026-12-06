<?php
declare(strict_types=1);

function ben_unread_notification_count(PDO $pdo, int $userId): int {
  if ($userId <= 0) return 0;
  $statement = $pdo->prepare(
    'SELECT COUNT(*) FROM notifications n
     WHERE n.user_id=? AND n.is_read=0
       AND (n.actor_user_id IS NULL OR NOT EXISTS (
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=n.user_id AND b.blocked_id=n.actor_user_id)
            OR (b.blocker_id=n.actor_user_id AND b.blocked_id=n.user_id)
       ))'
  );
  $statement->execute([$userId]);
  return (int)$statement->fetchColumn();
}

/**
 * Mark one notification read only while it remains visible under Trust blocks.
 * Returns false for missing, foreign, or currently hidden notifications.
 */
function ben_mark_notification_read(
  PDO $pdo,
  int $userId,
  int $notificationId
): bool {
  if ($userId <= 0 || $notificationId <= 0) return false;

  $statement = $pdo->prepare(
    'UPDATE notifications
        SET is_read=1
      WHERE id=? AND user_id=?
        AND (actor_user_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM user_blocks b
          WHERE (b.blocker_id=notifications.user_id
                 AND b.blocked_id=notifications.actor_user_id)
             OR (b.blocker_id=notifications.actor_user_id
                 AND b.blocked_id=notifications.user_id)
        ))'
  );
  $statement->execute([$notificationId, $userId]);
  return $statement->rowCount() > 0;
}

/**
 * Mark all currently visible unread notifications read for one account.
 * Bilateral Trust blocks are applied in the update itself, not only in feeds.
 */
function ben_mark_all_notifications_read(PDO $pdo, int $userId): int {
  if ($userId <= 0) return 0;

  $statement = $pdo->prepare(
    'UPDATE notifications
        SET is_read=1
      WHERE user_id=? AND is_read=0
        AND (actor_user_id IS NULL OR NOT EXISTS (
          SELECT 1 FROM user_blocks b
          WHERE (b.blocker_id=notifications.user_id
                 AND b.blocked_id=notifications.actor_user_id)
             OR (b.blocker_id=notifications.actor_user_id
                 AND b.blocked_id=notifications.user_id)
        ))'
  );
  $statement->execute([$userId]);
  return $statement->rowCount();
}
