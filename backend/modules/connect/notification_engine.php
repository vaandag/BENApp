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
