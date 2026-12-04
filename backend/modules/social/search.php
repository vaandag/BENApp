<?php
declare(strict_types=1);

/**
 * Search public user handles while respecting bilateral blocks.
 *
 * @return list<array<string, mixed>>
 */
function ben_social_search_users(PDO $pdo, string $query, int $viewerId = 0): array {
  $normalized = trim($query);
  if (strlen($normalized) < 2) return [];
  if (strlen($normalized) > 80) $normalized = substr($normalized, 0, 80);

  if ($viewerId > 0) {
    $statement = $pdo->prepare(
      'SELECT u.id,u.username,u.avatar_url,u.xp,u.coins,u.created_at
       FROM users u
       WHERE u.username LIKE ?
         AND u.id<>?
         AND NOT EXISTS (
           SELECT 1 FROM user_privacy_settings p
           WHERE p.user_id=u.id AND p.searchable=0
         )
         AND NOT EXISTS (
           SELECT 1 FROM user_blocks b
           WHERE (b.blocker_id=? AND b.blocked_id=u.id)
              OR (b.blocker_id=u.id AND b.blocked_id=?)
         )
       ORDER BY u.username
       LIMIT 30'
    );
    $statement->execute(['%' . $normalized . '%', $viewerId, $viewerId, $viewerId]);
  } else {
    $statement = $pdo->prepare(
      'SELECT u.id,u.username,u.avatar_url,u.xp,u.coins,u.created_at
       FROM users u
       WHERE u.username LIKE ?
         AND NOT EXISTS (
           SELECT 1 FROM user_privacy_settings p
           WHERE p.user_id=u.id AND p.searchable=0
         )
       ORDER BY u.username
       LIMIT 30'
    );
    $statement->execute(['%' . $normalized . '%']);
  }

  $rows = $statement->fetchAll(PDO::FETCH_ASSOC);
  return is_array($rows) ? $rows : [];
}
