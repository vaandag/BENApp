<?php
declare(strict_types=1);

/**
 * Dispatch BEN Connect messaging and notification endpoints.
 *
 * Public paths, authorization, rate limits and response envelopes are kept
 * compatible with the existing mobile clients.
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
    $sql="SELECT u.id,u.username,u.avatar_url,m.body AS preview,m.created_at,m.sender_id,m.is_read FROM users u JOIN (SELECT CASE WHEN sender_id=$uid THEN receiver_id ELSE sender_id END AS other_id,MAX(id) AS last_id FROM messages WHERE sender_id=$uid OR receiver_id=$uid GROUP BY other_id) x ON x.other_id=u.id JOIN messages m ON m.id=x.last_id AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$uid AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$uid)) ORDER BY m.id DESC";
    echo json_encode($pdo->query($sql)->fetchAll());exit;
  }
  if ($path === 'messages' && $method === 'GET') { $uid=ben_require_user_id($pdo);$other=(int)($query['with_user_id']??0);if($other>0){$blocked=$pdo->prepare('SELECT 1 FROM user_blocks WHERE (blocker_id=? AND blocked_id=?) OR (blocker_id=? AND blocked_id=?)');$blocked->execute([$uid,$other,$other,$uid]);if($blocked->fetchColumn()){ben_error('Bu kullanıcıyla mesajlaşma engellendi.',403,'USER_BLOCKED');}$s=$pdo->prepare('SELECT * FROM messages WHERE (sender_id=? AND receiver_id=?) OR (sender_id=? AND receiver_id=?) ORDER BY id');$s->execute([$uid,$other,$other,$uid]);}else{$s=$pdo->prepare('SELECT * FROM messages WHERE sender_id=? OR receiver_id=? ORDER BY id');$s->execute([$uid,$uid]);}echo json_encode($s->fetchAll());exit; }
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
    $uid=ben_require_user_id($pdo);
    $other=(int)($post['with_user_id']??$input['with_user_id']??0);
    if($other>0){$s=$pdo->prepare('UPDATE messages SET is_read=1 WHERE receiver_id=? AND sender_id=?');$s->execute([$uid,$other]);}
    else{$s=$pdo->prepare('UPDATE messages SET is_read=1 WHERE receiver_id=?');$s->execute([$uid]);}
    ben_ok();
  }
  if ($path === 'notifications/devices/register' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'notification-device-register:'.$uid, 30, 3600);
    ben_json(ben_notification_register_device(
      $pdo, $uid,
      (string)($input['device_id'] ?? ''),
      (string)($input['platform'] ?? ''),
      (string)($input['label'] ?? '')
    ));
  }
  if ($path === 'notifications/devices/unregister' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    $deviceId = trim((string)($input['device_id'] ?? ''));
    if ($deviceId === '') ben_error('Cihaz kimliği gerekli.', 422, 'INVALID_DEVICE_ID');
    $statement = $pdo->prepare('UPDATE notification_devices SET enabled=0 WHERE user_id=? AND device_id=?');
    $statement->execute([$uid, $deviceId]);
    ben_ok(['unregistered' => $statement->rowCount() > 0]);
  }
  if ($path === 'notifications/feed' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    $afterId = max(0, (int)($query['after_id'] ?? 0));
    $limit = max(1, min(100, (int)($query['limit'] ?? 30)));
    ben_json(ben_notification_feed($pdo, $uid, $afterId, $limit));
  }
  if (preg_match('#^notifications/(\\d+)$#', $path, $m) && $method === 'DELETE') {
    $uid = ben_require_user_id($pdo);
    $notificationId = (int)$m[1];
    $statement = $pdo->prepare('DELETE FROM notifications WHERE id=? AND user_id=?');
    $statement->execute([$notificationId, $uid]);
    echo json_encode(['ok' => true, 'deleted' => $statement->rowCount() > 0]);
    exit;
  }

  if (preg_match('#^notifications/(\\d+)/read$#', $path, $m) && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    $statement = $pdo->prepare('UPDATE notifications SET is_read=1 WHERE id=? AND user_id=?');
    $statement->execute([(int)$m[1], $uid]);
    ben_ok(['read' => $statement->rowCount() > 0]);
  }
  if ($path === 'notifications/unread-count' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    ben_json(['count' => ben_unread_notification_count($pdo, $uid)]);
  }
  if ($path === 'notifications/read' && $method === 'POST') { $uid=ben_require_user_id($pdo); $pdo->prepare('UPDATE notifications SET is_read=1 WHERE user_id=?')->execute([$uid]); echo json_encode(['ok'=>true]); exit; }
  if ($path === 'notifications' && $method === 'GET') { $uid=ben_require_user_id($pdo); $s=$pdo->prepare('SELECT id,type,text,is_read,created_at,target_type,target_id,actor_user_id FROM notifications WHERE user_id=? ORDER BY id DESC LIMIT 100'); $s->execute([$uid]); echo json_encode($s->fetchAll()); exit; }
}
