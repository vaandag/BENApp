<?php
declare(strict_types=1);

/**
 * BEN's first-party notification delivery registry.
 * This stores app installations and notification delivery cursors only.
 * It deliberately does not store APNs/FCM credentials or pretend to wake
 * a suspended app; native push transports are a separate OS integration.
 */

function ben_notification_register_device(PDO $pdo, int $userId, string $deviceId, string $platform, string $label): array {
  if ($userId <= 0) ben_error('Oturum gerekli.', 401, 'AUTH_REQUIRED');
  $deviceId = trim($deviceId);
  $platform = strtolower(trim($platform));
  $label = trim($label);
  if (!preg_match('/^[A-Za-z0-9._:-]{12,128}$/', $deviceId)) {
    ben_error('Cihaz kimliği geçersiz.', 422, 'INVALID_DEVICE_ID');
  }
  if (!in_array($platform, ['ios', 'android'], true)) {
    ben_error('Platform ios veya android olmalı.', 422, 'INVALID_PLATFORM');
  }
  if (strlen($label) > 80) ben_error('Cihaz adı çok uzun.', 422, 'INVALID_DEVICE_LABEL');

  $statement = $pdo->prepare(
    'INSERT INTO notification_devices(user_id,device_id,platform,label,enabled,last_seen_at)
     VALUES(?,?,?,?,1,CURRENT_TIMESTAMP)
     ON CONFLICT(device_id) DO UPDATE SET
       user_id=excluded.user_id, platform=excluded.platform,
       label=excluded.label, enabled=1, last_seen_at=CURRENT_TIMESTAMP'
  );
  $statement->execute([$userId, $deviceId, $platform, $label]);
  return ['registered' => true, 'platform' => $platform];
}

/**
 * Recover destination IDs for older notifications only when the originating
 * event can be matched uniquely by actor, recipient and its stored event time.
 *
 * Older app/server versions inserted notification rows before target IDs were
 * added. We never guess from message text or choose among multiple candidates.
 */
function ben_notification_resolve_legacy_targets(
  PDO $pdo,
  int $userId,
  array $items
): array {
  if ($userId <= 0 || $items === []) return $items;

  foreach ($items as $index => $item) {
    if ((int)($item['target_id'] ?? 0) > 0) continue;

    $type = strtolower(trim((string)($item['type'] ?? '')));
    $actorId = (int)($item['actor_user_id'] ?? 0);
    $createdAt = trim((string)($item['created_at'] ?? ''));
    if ($actorId <= 0 || $createdAt === '') continue;

    $sql = null;
    $params = [];

    if (in_array($type, ['like', 'post_like', 'memory_like'], true)) {
      $sql = 'SELECT DISTINCT m.id AS memory_id, NULL AS comment_id
              FROM memory_likes l
              JOIN memories m ON m.id=l.memory_id
              WHERE l.user_id=? AND m.user_id=? AND l.created_at=?
                AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)';
      $params = [$actorId, $userId, $createdAt];
    } elseif ($type === 'comment') {
      $sql = 'SELECT c.memory_id AS memory_id, c.id AS comment_id
              FROM comments c
              JOIN memories m ON m.id=c.memory_id
              WHERE c.user_id=? AND m.user_id=?
                AND c.parent_comment_id IS NULL AND c.updated_at=?
                AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)';
      $params = [$actorId, $userId, $createdAt];
    } elseif ($type === 'comment_reply') {
      $sql = 'SELECT c.memory_id AS memory_id, c.id AS comment_id
              FROM comments c
              JOIN comments parent ON parent.id=c.parent_comment_id
              JOIN memories m ON m.id=c.memory_id
              WHERE c.user_id=? AND parent.user_id=?
                AND c.parent_comment_id IS NOT NULL AND c.updated_at=?
                AND (m.privacy=? OR m.user_id=? OR
                  (m.privacy=? AND EXISTS(
                    SELECT 1 FROM follows f
                    WHERE f.follower_id=? AND f.following_id=m.user_id
                  )))
                AND NOT EXISTS(
                  SELECT 1 FROM user_blocks b
                  WHERE (b.blocker_id=? AND b.blocked_id=m.user_id)
                     OR (b.blocker_id=m.user_id AND b.blocked_id=?)
                )
                AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)';
      $params = [$actorId, $userId, $createdAt, 'public', $userId,
                 'followers', $userId, $userId, $userId];
    } elseif ($type === 'comment_like') {
      $sql = 'SELECT c.memory_id AS memory_id, c.id AS comment_id
              FROM comment_likes cl
              JOIN comments c ON c.id=cl.comment_id
              JOIN memories m ON m.id=c.memory_id
              WHERE cl.user_id=? AND c.user_id=? AND cl.created_at=?
                AND (m.privacy=? OR m.user_id=? OR
                  (m.privacy=? AND EXISTS(
                    SELECT 1 FROM follows f
                    WHERE f.follower_id=? AND f.following_id=m.user_id
                  )))
                AND NOT EXISTS(
                  SELECT 1 FROM user_blocks b
                  WHERE (b.blocker_id=? AND b.blocked_id=m.user_id)
                     OR (b.blocker_id=m.user_id AND b.blocked_id=?)
                )
                AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)';
      $params = [$actorId, $userId, $createdAt, 'public', $userId,
                 'followers', $userId, $userId, $userId];
    }

    if ($sql === null) continue;

    try {
      $statement = $pdo->prepare($sql);
      $statement->execute($params);
      $candidates = $statement->fetchAll(PDO::FETCH_ASSOC);
    } catch (Throwable $error) {
      continue;
    }

    if ($candidates === []) continue;
    $memoryIds = array_values(array_unique(array_filter(
      array_map(static fn($row) => (int)($row['memory_id'] ?? 0), $candidates),
      static fn($id) => $id > 0
    )));
    if (count($memoryIds) !== 1) continue;

    $item['target_type'] = 'memory';
    $item['target_id'] = $memoryIds[0];

    $commentIds = array_values(array_unique(array_filter(
      array_map(static fn($row) => (int)($row['comment_id'] ?? 0), $candidates),
      static fn($id) => $id > 0
    )));
    if (count($commentIds) === 1) {
      $item['target_comment_id'] = $commentIds[0];
    }

    $items[$index] = $item;
  }

  return $items;
}

function ben_notification_feed(PDO $pdo, int $userId, int $afterId, int $limit): array {
  // Fetch the raw page before filtering actors. The cursor must advance over
  // hidden notifications too, otherwise an all-hidden page can trap clients
  // on the same cursor forever.
  $statement = $pdo->prepare(
    'SELECT n.id,n.type,n.text,n.is_read,n.created_at,n.target_type,n.target_id,
            n.actor_user_id,n.target_comment_id,
            CASE WHEN n.actor_user_id IS NULL OR NOT EXISTS (
              SELECT 1 FROM user_blocks b
              WHERE (b.blocker_id=n.user_id AND b.blocked_id=n.actor_user_id)
                 OR (b.blocker_id=n.actor_user_id AND b.blocked_id=n.user_id)
            ) THEN 1 ELSE 0 END AS actor_visible
     FROM notifications n
     WHERE n.user_id=? AND n.id>? ORDER BY n.id ASC LIMIT ?'
  );
  $statement->bindValue(1, $userId, PDO::PARAM_INT);
  $statement->bindValue(2, max(0, $afterId), PDO::PARAM_INT);
  $statement->bindValue(3, max(1, min(100, $limit)), PDO::PARAM_INT);
  $statement->execute();
  $rawItems = $statement->fetchAll(PDO::FETCH_ASSOC);
  $nextCursor = $rawItems
    ? (int)$rawItems[count($rawItems) - 1]['id']
    : max(0, $afterId);
  $items = [];
  foreach ($rawItems as $item) {
    if ((int)($item['actor_visible'] ?? 1) !== 1) continue;
    unset($item['actor_visible']);
    $items[] = $item;
  }
  $items = ben_notification_resolve_legacy_targets($pdo, $userId, $items);

  return [
    'items' => $items,
    'next_cursor' => $nextCursor,
    'unread_count' => ben_unread_notification_count($pdo, $userId),
  ];
}
