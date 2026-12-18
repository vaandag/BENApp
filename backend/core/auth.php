<?php
declare(strict_types=1);

/**
 * Bearer tokens are returned to clients once but stored as SHA-256 digests.
 * Legacy plaintext sessions are upgraded on their first successful use.
 */
function ben_bearer_token(): ?string {
  $header = trim((string)($_SERVER['HTTP_AUTHORIZATION'] ?? ''));
  if ($header === '' || !preg_match('/^Bearer\s+([A-Za-z0-9._~-]{20,512})$/i', $header, $m)) {
    return null;
  }
  return $m[1];
}

function ben_session_token_digest(string $token): string {
  return 'sha256:' . hash('sha256', $token);
}

/** Count UTF-8 characters while respecting bcrypt's 72-byte input ceiling. */
function ben_password_meets_policy(string $password): bool {
  $characters = preg_match_all('/./us', $password);
  return $characters !== false && $characters >= 8 && strlen($password) <= 72;
}

/**
 * Resolve a session using its digest first. A still-valid legacy plaintext
 * token is migrated in place after it has been authenticated.
 */
function ben_session_user_id(PDO $pdo, string $token): int {
  $token = trim($token);
  if ($token === '' || !preg_match('/^[A-Za-z0-9._~-]{20,512}$/D', $token)) {
    return 0;
  }

  $digest = ben_session_token_digest($token);
  $statement = $pdo->prepare(
    'SELECT token, user_id FROM sessions
     WHERE token IN (?, ?)
       AND expires_at > CURRENT_TIMESTAMP
     ORDER BY CASE WHEN token = ? THEN 0 ELSE 1 END
     LIMIT 1'
  );
  $statement->execute([$digest, $token, $digest]);
  $session = $statement->fetch(PDO::FETCH_ASSOC);
  if (!is_array($session)) return 0;

  $userId = (int)$session['user_id'];
  $storedToken = (string)$session['token'];
  if ($userId <= 0) return 0;

  if (hash_equals($token, $storedToken)) {
    try {
      $upgrade = $pdo->prepare(
        'UPDATE sessions SET token=?
         WHERE token=? AND user_id=? AND expires_at>CURRENT_TIMESTAMP'
      );
      $upgrade->execute([$digest, $token, $userId]);
      if ($upgrade->rowCount() < 1) {
        // Another request may have upgraded or revoked the legacy row first.
        $check = $pdo->prepare(
          'SELECT 1 FROM sessions
           WHERE token=? AND user_id=? AND expires_at>CURRENT_TIMESTAMP'
        );
        $check->execute([$digest, $userId]);
        if (!$check->fetchColumn()) return 0;
      }
    } catch (PDOException $error) {
      // Never expose a token in logs. Fail closed if migration cannot complete.
      error_log('BEN legacy session token upgrade failed: ' . $error->getCode());
      return 0;
    }
  }

  return $userId;
}

/** Create a fresh opaque session and persist only its one-way digest. */
function ben_create_session(PDO $pdo, int $userId, int $lifetimeDays = 30): string {
  if ($userId <= 0) throw new InvalidArgumentException('A positive user ID is required.');
  if ($lifetimeDays < 1 || $lifetimeDays > 365) {
    throw new InvalidArgumentException('Session lifetime is outside the supported range.');
  }

  $token = bin2hex(random_bytes(32));
  $pdo->prepare(
    "INSERT INTO sessions(token,user_id,expires_at)
     VALUES(?,?,datetime('now','+' || ? || ' days'))"
  )->execute([ben_session_token_digest($token), $userId, $lifetimeDays]);
  return $token;
}


/**
 * Migrate a bounded batch of remaining legacy plaintext session tokens.
 * The prefix distinguishes digests from legacy 64-character hex tokens.
 * Safe to run while the API is online: updates only the exact legacy value
 * selected, so a concurrent first-use migration is not overwritten.
 */
function ben_migrate_legacy_session_token_batch(PDO $pdo, int $limit = 500): int {
  if ($limit < 1 || $limit > 5000) {
    throw new InvalidArgumentException('Session migration batch size is outside the supported range.');
  }

  $select = $pdo->prepare(
    "SELECT token, user_id FROM sessions
     WHERE token NOT LIKE 'sha256:%'
     ORDER BY created_at ASC
     LIMIT ?"
  );
  $select->bindValue(1, $limit, PDO::PARAM_INT);
  $select->execute();
  $rows = $select->fetchAll(PDO::FETCH_ASSOC);
  if ($rows === []) return 0;

  $pdo->beginTransaction();
  try {
    $update = $pdo->prepare(
      'UPDATE sessions SET token=? WHERE token=? AND user_id=?'
    );
    foreach ($rows as $row) {
      $legacyToken = (string)$row['token'];
      $userId = (int)$row['user_id'];
      $update->execute([
        ben_session_token_digest($legacyToken),
        $legacyToken,
        $userId,
      ]);
    }
    $pdo->commit();
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }

  // Return scanned rows, not only affected rows, so a concurrent migration
  // cannot leave later batches unprocessed by the CLI loop.
  return count($rows);
}

/** Revoke both a digest-backed session and a legacy plaintext session. */
function ben_revoke_session(PDO $pdo, string $token): int {
  $token = trim($token);
  if ($token === '' || !preg_match('/^[A-Za-z0-9._~-]{20,512}$/D', $token)) return 0;
  $statement = $pdo->prepare('DELETE FROM sessions WHERE token IN (?, ?)');
  $statement->execute([ben_session_token_digest($token), $token]);
  return $statement->rowCount();
}

function ben_optional_user_id(PDO $pdo): int {
  static $resolved;
  if ($resolved !== null) return $resolved;
  $token = ben_bearer_token();
  if ($token === null) return $resolved = 0;
  return $resolved = ben_session_user_id($pdo, $token);
}

function ben_require_user_id(PDO $pdo): int {
  $uid = ben_optional_user_id($pdo);
  if ($uid <= 0) ben_error('Oturum gerekli.', 401, 'AUTH_REQUIRED');
  return $uid;
}

/**
 * Apply a fixed-window rate limit. Buckets contain only hashes, never raw
 * email addresses or IP addresses. SQLite upsert keeps the counter atomic.
 */
function ben_enforce_rate_limit(PDO $pdo, string $bucket, int $limit, int $windowSeconds): void {
  $now = time();
  $key = hash('sha256', $bucket);
  $resetAt = $now + max(1, $windowSeconds);

  $sql = "INSERT INTO auth_rate_limits(bucket_key,attempts,reset_at) VALUES(?,1,?)
          ON CONFLICT(bucket_key) DO UPDATE SET
            attempts = CASE
              WHEN auth_rate_limits.reset_at <= ? THEN 1
              ELSE auth_rate_limits.attempts + 1
            END,
            reset_at = CASE
              WHEN auth_rate_limits.reset_at <= ? THEN excluded.reset_at
              ELSE auth_rate_limits.reset_at
            END";
  $pdo->prepare($sql)->execute([$key, $resetAt, $now, $now]);

  $st = $pdo->prepare('SELECT attempts,reset_at FROM auth_rate_limits WHERE bucket_key=?');
  $st->execute([$key]);
  $row = $st->fetch(PDO::FETCH_ASSOC) ?: ['attempts' => 1, 'reset_at' => $resetAt];

  if ((int)$row['attempts'] > $limit) {
    $retryAfter = max(1, (int)$row['reset_at'] - $now);
    header('Retry-After: ' . (string)$retryAfter);
    ben_error('Çok fazla deneme yapıldı. Lütfen bir süre sonra tekrar dene.', 429, 'RATE_LIMITED');
  }

  // Occasional bounded cleanup; raw identifiers are never stored.
  if (($now % 300) === 0) {
    $cutoff = $now - 86400;
    $pdo->prepare('DELETE FROM auth_rate_limits WHERE reset_at < ?')->execute([$cutoff]);
  }
}
