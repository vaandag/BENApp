<?php
declare(strict_types=1);


/**
 * Live broadcast is deferred beyond BEN V1. It is opt-in for a future release.
 * The default is deliberately disabled when the environment setting is absent.
 */
function ben_live_broadcasting_enabled(): bool {
  $value = getenv('BEN_LIVE_BROADCASTING_ENABLED');
  return is_string($value) &&
    in_array(strtolower(trim($value)), ['1', 'true', 'yes', 'on'], true);
}

/**
 * Reject live-only API operations while the V1 broadcast feature is disabled.
 */
function ben_require_live_broadcasting_enabled(): void {
  if (!ben_live_broadcasting_enabled()) {
    ben_error(
      'Canlı yayın BEN V1 kapsamında devre dışıdır.',
      410,
      'LIVE_FEATURE_DISABLED'
    );
  }
}


/**
 * Build a public ICE configuration with short-lived, account-scoped coturn
 * credentials. The shared TURN secret is read only on the server and never
 * included in the returned payload.
 *
 * BEN_TURN_URLS accepts comma-separated turn:/turns: endpoints, optionally
 * with a port and ?transport=udp|tcp.
 *
 * @return array{ice_servers: array<int, array<string, mixed>>, turn_available: bool}
 */
function ben_live_ice_server_configuration(int $userId, ?int $now = null): array {
  if ($userId <= 0) {
    throw new InvalidArgumentException('A positive authenticated user ID is required.');
  }

  $servers = [[
    'urls' => [
      'stun:stun.l.google.com:19302',
      'stun:stun.cloudflare.com:3478',
    ],
  ]];

  $rawUrls = trim((string)ben_env('BEN_TURN_URLS', ''));
  $turnSecret = trim((string)ben_env('BEN_TURN_SHARED_SECRET', ''));
  if ($rawUrls === '' || $turnSecret === '') {
    return ['ice_servers' => $servers, 'turn_available' => false];
  }

  $turnUrls = [];
  foreach (explode(',', $rawUrls) as $rawUrl) {
    $url = trim($rawUrl);
    if ($url === '' ||
        !preg_match(
          '/^turns?:(?:\[[0-9a-f:.]+\]|[a-z0-9.-]+)(?::([0-9]{1,5}))?(?:\?transport=(udp|tcp))?$/iD',
          $url,
          $matches
        )) {
      continue;
    }

    if (isset($matches[1]) && $matches[1] !== '') {
      $port = (int)$matches[1];
      if ($port < 1 || $port > 65535) continue;
    }

    if (!in_array($url, $turnUrls, true)) $turnUrls[] = $url;
  }

  if ($turnUrls === []) {
    return ['ice_servers' => $servers, 'turn_available' => false];
  }

  // Coturn REST API credentials expire after one hour and are scoped to the
  // authenticated account. Injecting $now keeps the signature deterministic
  // in regression tests without changing production behavior.
  $expiresAt = ($now ?? time()) + 3600;
  $username = $expiresAt . ':' . $userId;
  $credential = base64_encode(hash_hmac('sha1', $username, $turnSecret, true));

  $servers[] = [
    'urls' => $turnUrls,
    'username' => $username,
    'credential' => $credential,
  ];

  return ['ice_servers' => $servers, 'turn_available' => true];
}

/**
 * End live rooms whose host heartbeat has expired and remove orphaned peers/signals.
 * Host heartbeats arrive every 12 seconds; 75 seconds tolerates brief mobile-network gaps.
 */
function ben_prune_stale_live_sessions(PDO $pdo): int {
  $pdo->beginTransaction();
  try {
    $pdo->exec(
      "UPDATE lives SET status='ended'
       WHERE status='live'
         AND NOT EXISTS (
           SELECT 1 FROM live_peers host
           WHERE host.live_id=lives.id AND host.role='host'
             AND host.last_seen_at > datetime('now','-75 seconds')
         )"
    );
    $ended = (int)$pdo->query('SELECT changes()')->fetchColumn();
    $pdo->exec(
      "DELETE FROM live_peers
       WHERE live_id IN (SELECT id FROM lives WHERE status <> 'live')"
    );
    $pdo->exec(
      "DELETE FROM live_peers WHERE last_seen_at < datetime('now','-90 seconds')"
    );
    $pdo->exec(
      "DELETE FROM live_signals
       WHERE live_id IN (SELECT id FROM lives WHERE status <> 'live')
          OR NOT EXISTS (
            SELECT 1 FROM live_peers p
            WHERE p.live_id=live_signals.live_id AND p.peer_id=live_signals.from_peer
          )
          OR NOT EXISTS (
            SELECT 1 FROM live_peers p
            WHERE p.live_id=live_signals.live_id AND p.peer_id=live_signals.to_peer
          )"
    );
    $pdo->commit();
    return $ended;
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}

/**
 * Return active live rooms and viewer counts with bilateral Trust blocks applied.
 * A blocked host is omitted from discovery; blocked viewers are excluded from
 * the aggregate count shown to this caller.
 */
function ben_get_active_live_sessions(PDO $pdo, int $viewerId): array {
  $statement = $pdo->prepare(
    "SELECT l.*,u.username,u.avatar_url,
       (SELECT COUNT(*) FROM live_peers lp
        WHERE lp.live_id=l.id AND lp.role='viewer'
          AND lp.last_seen_at > datetime('now','-30 seconds')
          AND NOT EXISTS (
            SELECT 1 FROM user_blocks b
            WHERE (b.blocker_id=? AND b.blocked_id=lp.user_id)
               OR (b.blocker_id=lp.user_id AND b.blocked_id=?)
          )
       ) AS viewers
     FROM lives l
     LEFT JOIN users u ON u.id=l.user_id
     WHERE l.status='live'
       AND NOT EXISTS (
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=? AND b.blocked_id=l.user_id)
            OR (b.blocker_id=l.user_id AND b.blocked_id=?)
       )
     ORDER BY l.id DESC"
  );
  $statement->execute([$viewerId, $viewerId, $viewerId, $viewerId]);
  return $statement->fetchAll(PDO::FETCH_ASSOC);
}

/** Confirm the host is still present before accepting a viewer's signaling poll. */
function ben_live_has_active_host(PDO $pdo, int $liveId): bool {
  if ($liveId <= 0) return false;
  $statement = $pdo->prepare(
    "SELECT 1 FROM lives l
     JOIN live_peers host ON host.live_id=l.id AND host.role='host'
     WHERE l.id=? AND l.status='live'
       AND host.last_seen_at > datetime('now','-75 seconds')
     LIMIT 1"
  );
  $statement->execute([$liveId]);
  return $statement->fetchColumn() !== false;
}


/**
 * Read a peer's signaling queue. New clients retain rows until they explicitly
 * acknowledge successful local processing; legacy clients keep destructive
 * read semantics for backwards compatibility.
 *
 * @return array<int, array<string, mixed>>
 */
function ben_get_live_signals(
  PDO $pdo,
  int $liveId,
  string $peerId,
  int $userId,
  bool $retainForAck = false
): array {
  if ($liveId <= 0 || $peerId === '' || $userId <= 0) {
    throw new DomainException('Geçerli canlı bağlantı bilgisi gerekli.', 422);
  }
  if (!ben_live_has_active_host($pdo, $liveId)) {
    throw new DomainException('Canlı yayın sona erdi veya yayıncı bağlantısı kesildi.', 404);
  }

  $peer = $pdo->prepare(
    'SELECT 1 FROM live_peers WHERE peer_id=? AND live_id=? AND user_id=?'
  );
  $peer->execute([$peerId, $liveId, $userId]);
  if (!$peer->fetchColumn()) {
    throw new DomainException('Canlı bağlantı kimliği doğrulanamadı.', 403);
  }

  $statement = $pdo->prepare(
    'SELECT s.id,s.from_peer,s.to_peer,s.kind,s.payload,s.created_at
     FROM live_signals s
     JOIN live_peers sender
       ON sender.peer_id=s.from_peer AND sender.live_id=s.live_id
     WHERE s.live_id=? AND s.to_peer=?
       AND NOT EXISTS (
         SELECT 1 FROM user_blocks b
         WHERE (b.blocker_id=? AND b.blocked_id=sender.user_id)
            OR (b.blocker_id=sender.user_id AND b.blocked_id=?)
       )
     ORDER BY s.id
     LIMIT 100'
  );
  $statement->execute([$liveId, $peerId, $userId, $userId]);
  $signals = $statement->fetchAll(PDO::FETCH_ASSOC);

  if (!$retainForAck && $signals !== []) {
    $ids = array_map(
      static fn(array $signal): int => (int)$signal['id'],
      $signals
    );
    $placeholders = implode(',', array_fill(0, count($ids), '?'));
    $pdo->prepare(
      "DELETE FROM live_signals WHERE live_id=? AND to_peer=? AND id IN ($placeholders)"
    )->execute([$liveId, $peerId, ...$ids]);
  }

  foreach ($signals as &$signal) {
    $signal['payload'] = json_decode((string)$signal['payload'], true) ?? [];
  }
  unset($signal);

  return $signals;
}

/**
 * Acknowledge only signaling rows addressed to the authenticated peer.
 * Repeated acknowledgements are safe and return zero once already deleted.
 */
function ben_ack_live_signals(
  PDO $pdo,
  int $liveId,
  string $peerId,
  int $userId,
  array $signalIds
): int {
  if ($liveId <= 0 || $peerId === '' || $userId <= 0 || count($signalIds) > 100) {
    throw new DomainException('Geçerli canlı sinyal onayı gerekli.', 422);
  }

  $ids = [];
  foreach ($signalIds as $rawId) {
    if ((!is_int($rawId) && !(is_string($rawId) && ctype_digit($rawId))) ||
        (int)$rawId <= 0) {
      throw new DomainException('Sinyal kimlikleri pozitif tam sayı olmalı.', 422);
    }
    $ids[] = (int)$rawId;
  }
  $ids = array_values(array_unique($ids));
  if ($ids === []) return 0;

  $peer = $pdo->prepare(
    "SELECT 1 FROM live_peers p
     JOIN lives l ON l.id=p.live_id AND l.status='live'
     WHERE p.peer_id=? AND p.live_id=? AND p.user_id=?"
  );
  $peer->execute([$peerId, $liveId, $userId]);
  if (!$peer->fetchColumn()) {
    throw new DomainException('Canlı bağlantı kimliği doğrulanamadı.', 403);
  }

  $placeholders = implode(',', array_fill(0, count($ids), '?'));
  $delete = $pdo->prepare(
    "DELETE FROM live_signals
     WHERE live_id=? AND to_peer=? AND id IN ($placeholders)"
  );
  $delete->execute([$liveId, $peerId, ...$ids]);

  return $delete->rowCount();
}


/**
 * Register or refresh a peer without allowing one account to replace another's
 * peer identifier. Repeated joins from the same owner/room/role are idempotent.
 */
function ben_register_live_peer(
  PDO $pdo,
  string $peerId,
  int $liveId,
  int $userId,
  string $role
): void {
  if ($peerId === '' || strlen($peerId) > 100 || $liveId <= 0 || $userId <= 0 ||
      !in_array($role, ['host', 'viewer'], true)) {
    throw new DomainException('Geçersiz canlı bağlantı kimliği.', 422);
  }

  $existing = $pdo->prepare(
    'SELECT live_id,user_id,role FROM live_peers WHERE peer_id=?'
  );
  $existing->execute([$peerId]);
  $row = $existing->fetch(PDO::FETCH_ASSOC);
  if ($row) {
    if ((int)$row['live_id'] !== $liveId ||
        (int)$row['user_id'] !== $userId ||
        $row['role'] !== $role) {
      throw new DomainException('Bu canlı bağlantı kimliği zaten kullanımda.', 409);
    }
    $pdo->prepare(
      'UPDATE live_peers SET last_seen_at=CURRENT_TIMESTAMP WHERE peer_id=? AND user_id=?'
    )->execute([$peerId, $userId]);
    return;
  }

  $pdo->prepare(
    'INSERT INTO live_peers(peer_id,live_id,user_id,role) VALUES(?,?,?,?)'
  )->execute([$peerId, $liveId, $userId, $role]);
}

/**
 * Remove only the requesting account's own peer and its pending signals.
 */
function ben_remove_live_peer(PDO $pdo, string $peerId, int $liveId, int $userId): bool {
  $pdo->beginTransaction();
  try {
    $delete = $pdo->prepare(
      'DELETE FROM live_peers WHERE peer_id=? AND live_id=? AND user_id=?'
    );
    $delete->execute([$peerId, $liveId, $userId]);
    if ($delete->rowCount() === 0) {
      $pdo->commit();
      return false;
    }
    $pdo->prepare(
      'DELETE FROM live_signals WHERE live_id=? AND (from_peer=? OR to_peer=?)'
    )->execute([$liveId, $peerId, $peerId]);
    $pdo->commit();
    return true;
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}
