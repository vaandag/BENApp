<?php
declare(strict_types=1);

/**
 * First-party push registration and Firebase Cloud Messaging HTTP v1 delivery.
 * Service-account credentials stay on the PHP host; device tokens are scoped
 * to one authenticated installation and are never included in API responses.
 */
function ben_notification_register_device(
  PDO $pdo,
  int $userId,
  string $deviceId,
  string $platform,
  string $label,
  ?string $pushToken = null
): array {
  if ($userId <= 0) ben_error('Oturum gerekli.', 401, 'AUTH_REQUIRED');
  $deviceId = trim($deviceId);
  $platform = strtolower(trim($platform));
  $label = trim($label);
  $pushToken = $pushToken === null ? null : trim($pushToken);
  if (!preg_match('/^[A-Za-z0-9._:-]{12,128}$/', $deviceId)) {
    ben_error('Cihaz kimliği geçersiz.', 422, 'INVALID_DEVICE_ID');
  }
  if (!in_array($platform, ['ios', 'android'], true)) {
    ben_error('Platform ios veya android olmalı.', 422, 'INVALID_PLATFORM');
  }
  if (strlen($label) > 80) ben_error('Cihaz adı çok uzun.', 422, 'INVALID_DEVICE_LABEL');
  if ($pushToken !== null &&
      ($pushToken === '' || strlen($pushToken) > 4096 ||
       preg_match('/[\x00-\x20\x7f]/', $pushToken))) {
    ben_error('Push token geçersiz.', 422, 'INVALID_PUSH_TOKEN');
  }

  if ($pushToken !== null) {
    $pdo->prepare(
      'UPDATE notification_devices SET push_token=NULL
       WHERE push_token=? AND device_id<>?'
    )->execute([$pushToken, $deviceId]);
  }

  $statement = $pdo->prepare(
    'INSERT INTO notification_devices(user_id,device_id,platform,label,push_token,enabled,last_seen_at)
     VALUES(?,?,?,?,?,1,CURRENT_TIMESTAMP)
     ON CONFLICT(device_id) DO UPDATE SET
       user_id=excluded.user_id, platform=excluded.platform,
       label=excluded.label,
       push_token=COALESCE(excluded.push_token,notification_devices.push_token),
       enabled=1, last_seen_at=CURRENT_TIMESTAMP'
  );
  $statement->execute([$userId, $deviceId, $platform, $label, $pushToken]);
  return [
    'registered' => true,
    'platform' => $platform,
    'push_registered' => $pushToken !== null,
  ];
}

function ben_notification_fcm_service_account(): ?array {
  $encoded = trim((string)ben_env('BEN_FCM_SERVICE_ACCOUNT_JSON_BASE64', ''));
  if ($encoded === '') return null;
  $json = base64_decode($encoded, true);
  if (!is_string($json) || $json === '') return null;
  $account = json_decode($json, true);
  if (!is_array($account) ||
      trim((string)($account['project_id'] ?? '')) === '' ||
      trim((string)($account['client_email'] ?? '')) === '' ||
      trim((string)($account['private_key'] ?? '')) === '') {
    return null;
  }
  return $account;
}

function ben_notification_base64url(string $value): string {
  return rtrim(strtr(base64_encode($value), '+/', '-_'), '=');
}

function ben_notification_push_preview(string $value, int $limit = 180): string {
  if (preg_match('/^.{0,' . max(1, $limit) . '}/us', $value, $match) === 1) {
    return $match[0];
  }
  return substr($value, 0, max(1, $limit));
}

function ben_notification_http_post(
  string $url,
  string $content,
  array $headers,
  string $contentType = 'application/json',
  int $timeoutSeconds = 4
): array {
  $headerLines = ['Content-Type: ' . $contentType];
  foreach ($headers as $name => $value) {
    $headerLines[] = $name . ': ' . $value;
  }
  $context = stream_context_create([
    'http' => [
      'method' => 'POST',
      'header' => implode("\r\n", $headerLines),
      'content' => $content,
      'timeout' => max(1, $timeoutSeconds),
      'ignore_errors' => true,
    ],
    'ssl' => [
      'verify_peer' => true,
      'verify_peer_name' => true,
    ],
  ]);
  $body = @file_get_contents($url, false, $context);
  $status = 0;
  foreach (($http_response_header ?? []) as $header) {
    if (preg_match('#^HTTP/\S+\s+(\d{3})#', $header, $match)) {
      $status = (int)$match[1];
    }
  }
  return [
    'status_code' => $status,
    'body' => is_string($body) ? $body : '',
  ];
}

function ben_notification_fcm_access_token(array $account): ?string {
  static $cachedToken = null;
  static $expiresAt = 0;
  if (is_string($cachedToken) && $cachedToken !== '' && $expiresAt > time() + 60) {
    return $cachedToken;
  }

  $now = time();
  $header = ben_notification_base64url(json_encode([
    'alg' => 'RS256',
    'typ' => 'JWT',
  ], JSON_UNESCAPED_SLASHES) ?: '');
  $claims = ben_notification_base64url(json_encode([
    'iss' => (string)$account['client_email'],
    'scope' => 'https://www.googleapis.com/auth/firebase.messaging',
    'aud' => 'https://oauth2.googleapis.com/token',
    'iat' => $now,
    'exp' => $now + 3600,
  ], JSON_UNESCAPED_SLASHES) ?: '');
  $unsigned = $header . '.' . $claims;
  $privateKey = openssl_pkey_get_private((string)$account['private_key']);
  if ($privateKey === false ||
      !openssl_sign($unsigned, $signature, $privateKey, OPENSSL_ALGO_SHA256)) {
    return null;
  }
  $jwt = $unsigned . '.' . ben_notification_base64url($signature);
  $response = ben_notification_http_post(
    'https://oauth2.googleapis.com/token',
    http_build_query([
      'grant_type' => 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      'assertion' => $jwt,
    ]),
    [],
    'application/x-www-form-urlencoded',
    5
  );
  if ($response['status_code'] < 200 || $response['status_code'] >= 300) {
    return null;
  }
  $decoded = json_decode($response['body'], true);
  $token = is_array($decoded) ? trim((string)($decoded['access_token'] ?? '')) : '';
  $expiresIn = is_array($decoded) ? (int)($decoded['expires_in'] ?? 0) : 0;
  if ($token === '' || $expiresIn < 60) return null;
  $cachedToken = $token;
  $expiresAt = $now + $expiresIn;
  return $cachedToken;
}

/** @return array{ok:bool,status:string,invalid_token?:bool} */
function ben_notification_fcm_send(
  array $account,
  string $accessToken,
  string $deviceToken,
  array $notification,
  string $platform
): array {
  $projectId = rawurlencode((string)$account['project_id']);
  $text = ben_notification_push_preview((string)($notification['text'] ?? ''), 180);
  $data = [
    'notification_id' => (string)$notification['id'],
    'type' => (string)($notification['type'] ?? ''),
    'text' => $text,
    'target_type' => (string)($notification['target_type'] ?? ''),
    'target_id' => (string)($notification['target_id'] ?? ''),
    'actor_user_id' => (string)($notification['actor_user_id'] ?? ''),
    'target_comment_id' => (string)($notification['target_comment_id'] ?? ''),
  ];
  $title = 'BEN';
  $body = trim($text);
  if ($body === '') $body = 'Yeni bir bildirimin var.';
  $message = [
    'message' => [
      'token' => $deviceToken,
      'notification' => ['title' => $title, 'body' => $body],
      'data' => $data,
      'android' => [
        'priority' => 'HIGH',
        'notification' => [
          'channel_id' => 'ben_notifications',
          'sound' => 'default',
        ],
      ],
      'apns' => [
        'headers' => ['apns-priority' => '10'],
        'payload' => ['aps' => ['sound' => 'default']],
      ],
    ],
  ];
  $response = ben_notification_http_post(
    'https://fcm.googleapis.com/v1/projects/' . $projectId . '/messages:send',
    json_encode($message, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES) ?: '{}',
    ['Authorization' => 'Bearer ' . $accessToken],
    'application/json',
    5
  );
  $decoded = json_decode($response['body'], true);
  if ($response['status_code'] >= 200 && $response['status_code'] < 300) {
    return ['ok' => true, 'status' => 'sent'];
  }
  $errorStatus = is_array($decoded) ? (string)($decoded['error']['status'] ?? '') : '';
  $invalid = in_array($errorStatus, ['UNREGISTERED', 'NOT_FOUND'], true);
  $status = $errorStatus !== '' ? $errorStatus : 'HTTP_' . $response['status_code'];
  return ['ok' => false, 'status' => $status, 'invalid_token' => $invalid];
}

/**
 * Send due notification outbox items. A cron worker retries transient failures;
 * API responses also flush one item so ordinary notifications are delivered
 * immediately when the service credentials are configured.
 */
function ben_notification_dispatch_pending(PDO $pdo, int $limit = 1): array {
  $account = ben_notification_fcm_service_account();
  if ($account === null) return ['configured' => false, 'sent' => 0, 'failed' => 0];
  $accessToken = ben_notification_fcm_access_token($account);
  if ($accessToken === null) return ['configured' => true, 'sent' => 0, 'failed' => 0];

  $limit = max(1, min(50, $limit));
  $statement = $pdo->prepare(
    "SELECT o.notification_id,o.attempts,n.user_id,n.type,n.text,n.target_type,
            n.target_id,n.actor_user_id,n.target_comment_id
     FROM notification_push_outbox o
     JOIN notifications n ON n.id=o.notification_id
     WHERE o.status='pending' AND o.next_attempt_at<=CURRENT_TIMESTAMP
     ORDER BY o.notification_id LIMIT ?"
  );
  $statement->bindValue(1, $limit, PDO::PARAM_INT);
  $statement->execute();
  $rows = $statement->fetchAll(PDO::FETCH_ASSOC);
  $sent = 0;
  $failed = 0;

  foreach ($rows as $row) {
    $notificationId = (int)$row['notification_id'];
    // Claim one due row before network I/O. The two-minute lease prevents an
    // inline API response and the scheduled worker from sending it together.
    // A crashed worker leaves it retryable after the short lease expires.
    $claim = $pdo->prepare(
      "UPDATE notification_push_outbox
       SET next_attempt_at=datetime('now','+2 minutes')
       WHERE notification_id=? AND status='pending'
         AND next_attempt_at<=CURRENT_TIMESTAMP"
    );
    $claim->execute([$notificationId]);
    if ($claim->rowCount() !== 1) continue;

    $devices = $pdo->prepare(
      "SELECT d.id,d.push_token,d.platform
       FROM notification_devices d
       WHERE d.user_id=? AND d.enabled=1
         AND d.push_token IS NOT NULL AND d.push_token<>''
         AND NOT EXISTS (
           SELECT 1 FROM user_blocks b
           WHERE (b.blocker_id=d.user_id AND b.blocked_id=?)
              OR (b.blocker_id=? AND b.blocked_id=d.user_id)
         )
       ORDER BY d.id"
    );
    $actorId = (int)($row['actor_user_id'] ?? 0);
    $devices->execute([(int)$row['user_id'], $actorId, $actorId]);
    $targets = $devices->fetchAll(PDO::FETCH_ASSOC);
    $notificationId = (int)$row['notification_id'];
    if ($targets === []) {
      $pdo->prepare(
        "UPDATE notification_push_outbox SET status='skipped',
          last_error='NO_ACTIVE_PUSH_DEVICE',processed_at=CURRENT_TIMESTAMP
         WHERE notification_id=? AND status='pending'"
      )->execute([$notificationId]);
      continue;
    }

    $hasFailure = false;
    $lastStatus = '';
    foreach ($targets as $device) {
      $delivery = ben_notification_fcm_send(
        $account,
        $accessToken,
        (string)$device['push_token'],
        $row,
        (string)$device['platform']
      );
      if ($delivery['ok']) {
        $sent++;
        continue;
      }
      $hasFailure = true;
      $lastStatus = (string)$delivery['status'];
      if (($delivery['invalid_token'] ?? false) === true) {
        $pdo->prepare(
          'UPDATE notification_devices SET push_token=NULL
           WHERE id=? AND push_token=?'
        )->execute([(int)$device['id'], (string)$device['push_token']]);
      }
    }

    $attempts = (int)$row['attempts'] + 1;
    if (!$hasFailure) {
      $pdo->prepare(
        "UPDATE notification_push_outbox SET status='delivered',attempts=?,
          last_error=NULL,processed_at=CURRENT_TIMESTAMP
         WHERE notification_id=?"
      )->execute([$attempts, $notificationId]);
    } else {
      $failed++;
      $status = $attempts >= 12 ? 'failed' : 'pending';
      $delay = min(3600, 15 * (2 ** min(8, $attempts - 1)));
      $pdo->prepare(
        "UPDATE notification_push_outbox SET status=?,attempts=?,
          next_attempt_at=datetime('now',?),last_error=?,
          processed_at=CASE WHEN ?='failed' THEN CURRENT_TIMESTAMP ELSE NULL END
         WHERE notification_id=?"
      )->execute([
        $status,
        $attempts,
        '+' . $delay . ' seconds',
        substr($lastStatus, 0, 80),
        $status,
        $notificationId,
      ]);
    }
  }

  return ['configured' => true, 'sent' => $sent, 'failed' => $failed];
}

function ben_notification_try_dispatch_inline(PDO $pdo, int $limit = 1): void {
  try {
    ben_notification_dispatch_pending($pdo, $limit);
  } catch (Throwable $error) {
    error_log('[BEN PUSH] Inline dispatch failed: ' . get_class($error));
  }
}
