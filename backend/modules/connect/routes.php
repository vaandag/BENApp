<?php
declare(strict_types=1);

require_once __DIR__ . '/../trust/content_filter.php';

/**
 * Dispatch BEN Connect messaging and notification endpoints.
 *
 * Direct messaging, device push registration and administrator announcements remain available.
 */
function ben_dispatch_connect_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input,
  array $query,
  array $post
): void {
if ($path === 'messages/conversations' && $method === 'GET') {
    $uid=ben_require_user_id($pdo);
    $sql="SELECT u.id,u.username,u.avatar_url,m.body AS preview,m.created_at,m.sender_id,m.is_read,
      (SELECT COUNT(*) FROM messages unread_messages
        WHERE unread_messages.sender_id=u.id AND unread_messages.receiver_id=$uid
          AND unread_messages.is_read=0 AND unread_messages.deleted_at IS NULL) AS unread_count
      FROM users u
      JOIN (
        SELECT CASE WHEN sender_id=$uid THEN receiver_id ELSE sender_id END AS other_id,
               MAX(id) AS last_id
        FROM messages
        WHERE sender_id=$uid OR receiver_id=$uid
        GROUP BY other_id
      ) x ON x.other_id=u.id
      JOIN messages m ON m.id=x.last_id
      WHERE NOT EXISTS (
        SELECT 1 FROM user_blocks b
        WHERE (b.blocker_id=$uid AND b.blocked_id=u.id)
           OR (b.blocker_id=u.id AND b.blocked_id=$uid)
      )
      ORDER BY m.id DESC";
    echo json_encode($pdo->query($sql)->fetchAll());exit;
  }
  if ($path === 'messages' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    $rawOther = trim((string)($query['with_user_id'] ?? ''));
    $other = $rawOther === '' ? null : (int)$rawOther;
    $rawBeforeId = trim((string)($query['before_id'] ?? ''));
    $beforeId = $rawBeforeId === '' ? null : (int)$rawBeforeId;
    $rawLimit = trim((string)($query['limit'] ?? ''));
    $limit = $rawLimit === '' ? null : (int)$rawLimit;
    if ($other !== null && $other <= 0) {
      ben_error('Geçerli kullanıcı bulunamadı.', 422, 'INVALID_RECIPIENT');
    }
    try {
      ben_json(ben_list_messages($pdo, $uid, $other, $beforeId, $limit));
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 422,
        $status === 403 ? 'USER_BLOCKED' : 'INVALID_MESSAGE_QUERY'
      );
    }
  }
  if ($path === 'messages' && $method === 'POST') {
    $uid=ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'messages-user:'.$uid, 120, 3600);
    $receiver=(int)($input['receiver_id']??0);
    $body=trim((string)($input['body']??''));
    if($receiver<=0||$receiver===$uid||$body===''||strlen($body)>5000){
      ben_error('Geçerli bir alıcı ve 1-5000 karakterlik mesaj gerekli.',422,'INVALID_MESSAGE');
    }
    try {
      $messageId = ben_send_message($pdo, $uid, $receiver, $body);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $errorCode = match ($status) {
        403 => 'USER_BLOCKED',
        404 => 'RECIPIENT_NOT_FOUND',
        default => 'INVALID_MESSAGE',
      };
      ben_error($error->getMessage(), $status > 0 ? $status : 422, $errorCode);
    }
    echo json_encode(['ok'=>true,'id'=>$messageId]); exit;
  }
  if (preg_match('#^messages/(\\d+)/edit$#',$path,$m) && $method==='POST') {
    $uid=ben_require_user_id($pdo);
    $body=trim((string)($input['body']??''));
    if($body===''||strlen($body)>5000){ben_error('Mesaj 1-5000 karakter arasında olmalı.',422,'INVALID_MESSAGE');}
    ben_trust_moderation_enforce($body, 'direct message');
    $s=$pdo->prepare('UPDATE messages SET body=?,edited_at=CURRENT_TIMESTAMP WHERE id=? AND sender_id=? AND deleted_at IS NULL');
    $s->execute([$body,(int)$m[1],$uid]);
    if($s->rowCount()===0){ben_error('Mesaj bulunamadı veya düzenleme yetkin yok.',404,'MESSAGE_NOT_FOUND');}
    ben_ok();
  }
  if (preg_match('#^messages/(\\d+)$#',$path,$m) && $method==='DELETE') {
    $uid=ben_require_user_id($pdo);
    $s=$pdo->prepare('UPDATE messages SET deleted_at=CURRENT_TIMESTAMP, body=? WHERE id=? AND sender_id=? AND deleted_at IS NULL');
    $s->execute(['Bu mesaj silindi',(int)$m[1],$uid]);
    if($s->rowCount()===0){ben_error('Mesaj bulunamadı veya silme yetkin yok.',404,'MESSAGE_NOT_FOUND');}
    ben_ok();
  }
  if ($path === 'messages/read' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    $rawOther = trim((string)($post['with_user_id'] ?? $input['with_user_id'] ?? ''));
    $other = $rawOther === '' ? null : (int)$rawOther;
    if ($other !== null && $other <= 0) {
      ben_error('Geçerli bir konuşma gerekli.', 422, 'INVALID_MESSAGE_QUERY');
    }
    try {
      ben_mark_messages_read($pdo, $uid, $other);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 422,
        $status === 403 ? 'USER_BLOCKED' : 'INVALID_MESSAGE_QUERY'
      );
    }
    ben_ok();
  }
  if ($path === 'notifications/devices/register' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'notification-device-register:'.$uid, 30, 3600);
    ben_json(ben_notification_register_device(
      $pdo, $uid,
      (string)($input['device_id'] ?? ''),
      (string)($input['platform'] ?? ''),
      (string)($input['label'] ?? ''),
      isset($input['push_token']) ? (string)$input['push_token'] : null
    ));
  }
  if ($path === 'notifications/devices/unregister' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    $deviceId = trim((string)($input['device_id'] ?? ''));
    if ($deviceId === '') ben_error('Cihaz kimliği gerekli.', 422, 'INVALID_DEVICE_ID');
    $statement = $pdo->prepare('UPDATE notification_devices SET enabled=0,push_token=NULL WHERE user_id=? AND device_id=?');
    $statement->execute([$uid, $deviceId]);
    ben_ok(['unregistered' => $statement->rowCount() > 0]);
  }}

/**
 * Dispatch Connect regional chat routes.
 */
function ben_dispatch_connect_aux_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input,
  array $query
): void {if ($path === 'regional/messages' && $method === 'GET') { $viewer=ben_require_user_id($pdo); $rid=(int)($query['room_id']??0); $q=$pdo->prepare('SELECT rm.*,u.username,u.avatar_url FROM regional_messages rm LEFT JOIN users u ON u.id=rm.user_id WHERE rm.room_id=? AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=? AND b.blocked_id=rm.user_id) OR (b.blocker_id=rm.user_id AND b.blocked_id=?)) ORDER BY rm.id DESC LIMIT 100');$q->execute([$rid,$viewer,$viewer]);echo json_encode(array_reverse($q->fetchAll()));exit; }
  if ($path === 'regional/messages' && $method === 'POST') {
    $rid = (int)($input['room_id'] ?? 0);
    $uid = ben_require_user_id($pdo);
    $body = trim((string)($input['body'] ?? ''));
    if ($rid <= 0 || $body === '') ben_error('Geçerli oda ve mesaj gerekli.', 422, 'INVALID_REGIONAL_MESSAGE');
    ben_trust_moderation_enforce($body, 'regional chat');
    $insert = $pdo->prepare('INSERT INTO regional_messages(room_id,user_id,body) VALUES(?,?,?)');
    $insert->execute([$rid, $uid, $body]);
    ben_json(['ok' => true, 'id' => (int)$pdo->lastInsertId()]);
  }
}

/**
 * Dispatch administrator account search and announcement history/delivery.
 * Every path still verifies server-side administrator authorization.
 */
function ben_dispatch_connect_admin_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input,
  array $query
): void {
if ($path === 'admin/users' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    if (!ben_is_admin_user($uid)) ben_error('Yönetici yetkisi gerekli.', 403, 'ADMIN_REQUIRED');
    ben_enforce_rate_limit($pdo, 'admin-user-search:'.$uid, 120, 3600);
    $query = trim((string)($query['q'] ?? ''));
    if (strlen($query) < 2 || strlen($query) > 40) ben_json([]);
    ben_json(ben_admin_search_users($pdo, $query));
  }
  if ($path === 'admin/notifications' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    if (!ben_is_admin_user($uid)) ben_error('Yönetici yetkisi gerekli.', 403, 'ADMIN_REQUIRED');
    ben_enforce_rate_limit($pdo, 'admin-announcement-history:'.$uid, 120, 3600);
    $limit = max(1, min(100, (int)($query['limit'] ?? 50)));
    ben_json(ben_admin_announcement_history($pdo, $limit));
  }
  if ($path === 'admin/notifications' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    if (!ben_is_admin_user($uid)) ben_error('Yönetici yetkisi gerekli.', 403, 'ADMIN_REQUIRED');
    ben_enforce_rate_limit($pdo, 'admin-announcements:'.$uid, 20, 3600);
    $audience = trim((string)($input['audience'] ?? ''));
    $targetUserId = isset($input['user_id']) ? (int)$input['user_id'] : null;
    $title = (string)($input['title'] ?? '');
    $body = (string)($input['body'] ?? '');
    try {
      $result = ben_admin_send_announcement(
        $pdo, $uid, $audience, $targetUserId, $title, $body
      );
    } catch (DomainException $error) {
      $status = $error->getCode() >= 400 && $error->getCode() <= 599
        ? $error->getCode() : 422;
      $code = $status === 404 ? 'USER_NOT_FOUND' : 'INVALID_ANNOUNCEMENT';
      ben_error($error->getMessage(), $status, $code);
    }
    ben_json(['sent' => true] + $result);
  }
}
