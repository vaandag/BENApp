<?php
declare(strict_types=1);

/**
 * Remove notifications whose destination was deleted, expired, blocked, or
 * became inaccessible to the recipient. Called before inbox/count responses.
 */
function ben_prune_notifications(PDO $pdo, int $userId): void {
  if ($userId <= 0) return;

  $sql = <<<'SQL'
DELETE FROM notifications AS n
WHERE n.user_id = ?
  AND (
    (n.target_type = 'memory' AND NOT EXISTS (
      SELECT 1 FROM memories m
      WHERE m.id = n.target_id
        AND (m.expires_at IS NULL OR m.expires_at > CURRENT_TIMESTAMP)
        AND (
          m.privacy = 'public'
          OR m.user_id = n.user_id
          OR (m.privacy = 'followers' AND EXISTS (
            SELECT 1 FROM follows f
            WHERE f.follower_id = n.user_id AND f.following_id = m.user_id
          ))
        )
        AND NOT EXISTS (
          SELECT 1 FROM user_blocks b
          WHERE (b.blocker_id = n.user_id AND b.blocked_id = m.user_id)
             OR (b.blocker_id = m.user_id AND b.blocked_id = n.user_id)
        )
    ))
    OR (n.target_type = 'memory' AND n.target_comment_id IS NOT NULL AND NOT EXISTS (
      SELECT 1 FROM comments c
      JOIN memories m ON m.id = c.memory_id
      WHERE c.id = n.target_comment_id
        AND c.memory_id = n.target_id
        AND (m.expires_at IS NULL OR m.expires_at > CURRENT_TIMESTAMP)
        AND NOT EXISTS (
          SELECT 1 FROM user_blocks b
          WHERE (b.blocker_id = n.user_id AND b.blocked_id = c.user_id)
             OR (b.blocker_id = c.user_id AND b.blocked_id = n.user_id)
        )
    ))
    OR (n.target_type = 'user' AND NOT EXISTS (
      SELECT 1 FROM users u
      WHERE u.id = n.target_id
        AND NOT EXISTS (
          SELECT 1 FROM user_blocks b
          WHERE (b.blocker_id = n.user_id AND b.blocked_id = u.id)
             OR (b.blocker_id = u.id AND b.blocked_id = n.user_id)
        )
    ))
    OR (n.target_type = 'live' AND NOT EXISTS (
      SELECT 1 FROM lives l
      WHERE l.id = n.target_id AND l.status = 'live'
        AND NOT EXISTS (
          SELECT 1 FROM user_blocks b
          WHERE (b.blocker_id = n.user_id AND b.blocked_id = l.user_id)
             OR (b.blocker_id = l.user_id AND b.blocked_id = n.user_id)
        )
    ))
    OR (n.target_type = 'announcement' AND NOT EXISTS (
      SELECT 1 FROM admin_announcements a WHERE a.id = n.target_id
    ))
    OR (n.target_type IS NULL AND n.type IN (
      'like', 'comment', 'comment_reply', 'comment_like', 'follow', 'live_gift', 'message'
    ))
  )
SQL;
  $pdo->prepare($sql)->execute([$userId]);
}

function ben_unread_notification_count(PDO $pdo, int $userId): int {
  if ($userId <= 0) return 0;
  ben_prune_notifications($pdo, $userId);
  $statement = $pdo->prepare(
    'SELECT COUNT(*) FROM notifications WHERE user_id=? AND is_read=0'
  );
  $statement->execute([$userId]);
  return (int)$statement->fetchColumn();
}
