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
