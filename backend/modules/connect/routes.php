<?php
declare(strict_types=1);

require_once __DIR__ . '/../trust/content_filter.php';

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
    $read = ben_mark_notification_read($pdo, $uid, (int)$m[1]);
    ben_ok(['read' => $read]);
  }
  if ($path === 'notifications/unread-count' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    ben_json(['count' => ben_unread_notification_count($pdo, $uid)]);
  }
  if ($path === 'notifications/read' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    ben_mark_all_notifications_read($pdo, $uid);
    ben_ok();
  }
  if ($path === 'notifications' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    $statement = $pdo->prepare(
      'SELECT n.id,n.type,n.text,n.is_read,n.created_at,n.target_type,n.target_id,
              n.actor_user_id,n.target_comment_id
       FROM notifications n
       WHERE n.user_id=?
         AND (n.actor_user_id IS NULL OR NOT EXISTS (
           SELECT 1 FROM user_blocks b
           WHERE (b.blocker_id=n.user_id AND b.blocked_id=n.actor_user_id)
              OR (b.blocker_id=n.actor_user_id AND b.blocked_id=n.user_id)
         ))
       ORDER BY n.id DESC LIMIT 100'
    );
    $statement->execute([$uid]);
    $items = $statement->fetchAll(PDO::FETCH_ASSOC);
    ben_json(ben_notification_resolve_legacy_targets($pdo, $uid, $items));
  }
}

/**
 * Dispatch BEN Connect live-session, chat and signaling routes.
 * Existing endpoints, peer checks and authorization behavior are preserved.
 */
function ben_dispatch_connect_live_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input,
  array $query
): void {
  if ($path === 'live' || str_starts_with($path, 'live/')) {
    ben_require_live_broadcasting_enabled();
  }
if (preg_match('#^live/(\\d+)/chat$#', $path, $m) && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    $liveId = (int)$m[1];
    ben_enforce_rate_limit($pdo, 'live-chat-read-user:'.$uid, 900, 3600);
    ben_json(ben_get_live_chat($pdo, $liveId, $uid));
  }

  if (preg_match('#^live/(\\d+)/chat$#', $path, $m) && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    $liveId = (int)$m[1];
    ben_enforce_rate_limit($pdo, 'live-chat-user:'.$uid, 180, 3600);
    try {
      $message = ben_create_live_chat_message($pdo, $liveId, $uid, (string)($input['body'] ?? ''));
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(), $status, $status === 403 ? 'LIVE_CHAT_FORBIDDEN' : 'INVALID_LIVE_CHAT');
    }
    ben_json(['ok'=>true,'message'=>$message]);
  }

  if ($path === 'live' && $method === 'GET') {
    ben_prune_stale_live_sessions($pdo);
    $viewerId = ben_optional_user_id($pdo);
    ben_json(ben_get_active_live_sessions($pdo, $viewerId));
  }
  if ($path === 'live' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'live-start-user:'.$uid, 6, 3600);
    if ($uid <= 0) { http_response_code(401); echo json_encode(['ok'=>false,'message'=>'CANLI başlatmak için giriş yapmalısın.']); exit; }
    $check=$pdo->prepare('SELECT 1 FROM users WHERE id=?'); $check->execute([$uid]);
    if (!$check->fetchColumn()) { http_response_code(401); echo json_encode(['ok'=>false,'message'=>'Kullanıcı bulunamadı.']); exit; }
    $hostPeer=trim((string)($input['host_peer_id']??''));
    if ($hostPeer==='' || strlen($hostPeer)>100) { http_response_code(422); echo json_encode(['ok'=>false,'message'=>'Canlı yayın oturumu oluşturulamadı.']); exit; }
    ben_trust_moderation_enforce((string)($input['title']??'BEN CANLI'), 'live title');
    ben_trust_moderation_enforce((string)($input['place']??''), 'live place');
    $pdo->prepare("UPDATE lives SET status='ended' WHERE user_id=? AND status='live'")->execute([$uid]);
    $s=$pdo->prepare('INSERT INTO lives(user_id,title,place,status,host_peer_id) VALUES(?,?,?,?,?)');
    $s->execute([$uid,(string)($input['title']??'BEN CANLI'),(string)($input['place']??''),'live',$hostPeer]);
    $liveId=(int)$pdo->lastInsertId();
    $pdo->prepare('INSERT INTO live_peers(peer_id,live_id,user_id,role) VALUES(?,?,?,?)')->execute([$hostPeer,$liveId,$uid,'host']);
    echo json_encode(['ok'=>true,'id'=>$liveId,'user_id'=>$uid,'host_peer_id'=>$hostPeer]); exit;
  }
  if (preg_match('#^live/(\d+)/join$#',$path,$m) && $method==='POST') {
    $uid=ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'live-join-user:'.$uid, 60, 3600);
    ben_prune_stale_live_sessions($pdo); $liveId=(int)$m[1]; $peerId=trim((string)($input['peer_id']??''));
    if($uid<=0||$liveId<=0||$peerId===''||strlen($peerId)>100){http_response_code(422);echo json_encode(['ok'=>false,'message'=>'Canlı katılım bilgisi eksik.']);exit;}
    $q=$pdo->prepare("SELECT id,user_id,host_peer_id,title FROM lives WHERE id=? AND status='live'");$q->execute([$liveId]);$live=$q->fetch();
    if(!$live){http_response_code(404);echo json_encode(['ok'=>false,'message'=>'Canlı yayın bulunamadı.']);exit;}
    $blocked=$pdo->prepare('SELECT 1 FROM user_blocks WHERE (blocker_id=? AND blocked_id=?) OR (blocker_id=? AND blocked_id=?)');
    $blocked->execute([$uid,(int)$live['user_id'],(int)$live['user_id'],$uid]);
    if($blocked->fetchColumn()){ben_error('Engelleme nedeniyle bu canlı yayına katılamazsın.',403,'USER_BLOCKED');}
    try {
      ben_register_live_peer($pdo, $peerId, $liveId, $uid, 'viewer');
    } catch (DomainException $error) {
      ben_error($error->getMessage(), (int)$error->getCode() ?: 409, 'LIVE_PEER_ID_IN_USE');
    }
    echo json_encode(['ok'=>true,'live_id'=>$liveId,'host_peer_id'=>$live['host_peer_id'],'title'=>$live['title']]); exit;
  }
  if (preg_match('#^live/(\d+)/peers$#',$path,$m) && $method==='GET') {
    $uid=ben_require_user_id($pdo); $liveId=(int)$m[1];
    $owner=$pdo->prepare("SELECT user_id,host_peer_id FROM lives WHERE id=? AND status='live'");$owner->execute([$liveId]);$row=$owner->fetch();
    if(!$row || (int)$row['user_id']!==$uid){http_response_code(403);echo json_encode(['ok'=>false,'message'=>'Canlı izleyici listesine erişim yok.']);exit;}
    $pdo->prepare("DELETE FROM live_peers WHERE last_seen_at < datetime('now','-90 seconds')")->execute();
    $q=$pdo->prepare("SELECT p.peer_id,p.user_id,p.joined_at FROM live_peers p WHERE p.live_id=? AND p.role='viewer' AND p.last_seen_at > datetime('now','-30 seconds') AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=? AND b.blocked_id=p.user_id) OR (b.blocker_id=p.user_id AND b.blocked_id=?)) ORDER BY p.joined_at");$q->execute([$liveId,$uid,$uid]);
    echo json_encode(['ok'=>true,'peers'=>$q->fetchAll(),'host_peer_id'=>$row['host_peer_id']]); exit;
  }
  if (preg_match('#^live/(\\d+)/signals/ack$#', $path, $m) && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    $liveId = (int)$m[1];
    $peerId = trim((string)($input['peer_id'] ?? ''));
    $signalIds = $input['signal_ids'] ?? null;
    ben_enforce_rate_limit($pdo, 'live-signal-ack-user:'.$uid, 6000, 3600);
    if (!is_array($signalIds)) {
      ben_error('Sinyal kimlik listesi gerekli.', 422, 'INVALID_SIGNAL_ACK');
    }
    try {
      $acked = ben_ack_live_signals($pdo, $liveId, $peerId, $uid, $signalIds);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 422,
        $status === 403 ? 'LIVE_PEER_INVALID' : 'INVALID_SIGNAL_ACK'
      );
    }
    ben_json(['ok' => true, 'acked' => $acked]);
  }

  if (preg_match('#^live/(\\d+)/signals$#', $path, $m) && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    $liveId = (int)$m[1];
    $peerId = trim((string)($query['peer_id'] ?? ''));
    $retainForAck = (string)($query['ack_mode'] ?? '') === '1';
    ben_enforce_rate_limit($pdo, 'live-poll-user:'.$uid, 6000, 3600);
    try {
      $signals = ben_get_live_signals(
        $pdo,
        $liveId,
        $peerId,
        $uid,
        $retainForAck
      );
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      if ($status === 404) ben_prune_stale_live_sessions($pdo);
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 422,
        $status === 404 ? 'LIVE_ENDED' :
          ($status === 403 ? 'LIVE_PEER_INVALID' : 'INVALID_LIVE_SIGNAL')
      );
    }
    ben_json(['ok' => true, 'signals' => $signals]);
  }

  if (preg_match('#^live/(\d+)/signal$#',$path,$m) && $method==='POST') {
    $uid=ben_require_user_id($pdo); $liveId=(int)$m[1]; $fromPeer=trim((string)($input['from_peer']??''));
    ben_enforce_rate_limit($pdo, 'live-signal-user:'.$uid, 3600, 3600); $toPeer=trim((string)($input['to_peer']??'')); $kind=trim((string)($input['kind']??'')); $payload=$input['payload']??[];
    if($uid<=0||$liveId<=0||$fromPeer===''||$toPeer===''||!in_array($kind,['offer','answer','candidate'],true)){http_response_code(422);echo json_encode(['ok'=>false,'message'=>'Geçerli canlı sinyali gerekli.']);exit;}
    if(!is_array($payload)){http_response_code(422);echo json_encode(['ok'=>false,'message'=>'Geçersiz sinyal verisi.']);exit;}
    $owner=$pdo->prepare("SELECT 1 FROM lives WHERE id=? AND status='live'");$owner->execute([$liveId]);if(!$owner->fetchColumn()){http_response_code(404);echo json_encode(['ok'=>false,'message'=>'Canlı yayın sona ermiş.']);exit;}
    $q=$pdo->prepare('SELECT 1 FROM live_peers WHERE peer_id=? AND live_id=? AND user_id=?');$q->execute([$fromPeer,$liveId,$uid]);if(!$q->fetchColumn()){http_response_code(403);echo json_encode(['ok'=>false,'message'=>'Gönderen peer doğrulanamadı.']);exit;}
    $q=$pdo->prepare('SELECT user_id FROM live_peers WHERE peer_id=? AND live_id=?');$q->execute([$toPeer,$liveId]);$targetUser=(int)$q->fetchColumn();if($targetUser<=0){http_response_code(404);echo json_encode(['ok'=>false,'message'=>'Alıcı peer bulunamadı.']);exit;}
     $blocked=$pdo->prepare('SELECT 1 FROM user_blocks WHERE (blocker_id=? AND blocked_id=?) OR (blocker_id=? AND blocked_id=?)');$blocked->execute([$uid,$targetUser,$targetUser,$uid]);if($blocked->fetchColumn()){ben_error('Engelleme nedeniyle canlı yayın bağlantısı kurulamaz.',403,'USER_BLOCKED');}
    $encoded=json_encode($payload,JSON_UNESCAPED_UNICODE|JSON_UNESCAPED_SLASHES); if($encoded===false || strlen($encoded)>65536){http_response_code(413);echo json_encode(['ok'=>false,'message'=>'Sinyal verisi çok büyük.']);exit;}
    $pdo->prepare('INSERT INTO live_signals(live_id,from_peer,to_peer,kind,payload) VALUES(?,?,?,?,?)')->execute([$liveId,$fromPeer,$toPeer,$kind,$encoded]);
    $pdo->prepare('UPDATE live_peers SET last_seen_at=CURRENT_TIMESTAMP WHERE peer_id=?')->execute([$fromPeer]);
    echo json_encode(['ok'=>true]); exit;
  }
  if (preg_match('#^live/(\d+)/heartbeat$#',$path,$m) && $method==='POST') {
    $uid=ben_require_user_id($pdo);$liveId=(int)$m[1];$peerId=trim((string)($input['peer_id']??''));
    $q=$pdo->prepare("UPDATE live_peers SET last_seen_at=CURRENT_TIMESTAMP WHERE peer_id=? AND live_id=? AND user_id=? AND EXISTS(SELECT 1 FROM lives WHERE id=? AND status='live')");$q->execute([$peerId,$liveId,$uid,$liveId]);echo json_encode(['ok'=>$q->rowCount()>0]);exit;
  }
  if (preg_match('#^live/(\d+)/leave$#',$path,$m) && $method==='POST') {
    $uid=ben_require_user_id($pdo);$liveId=(int)$m[1];$peerId=trim((string)($input['peer_id']??''));
    $removed=ben_remove_live_peer($pdo,$peerId,$liveId,$uid);
    echo json_encode(['ok'=>$removed]);exit;
  }
  if (preg_match('#^live/(\d+)/stop$#',$path,$m) && $method==='POST') {
    $uid=ben_require_user_id($pdo);$liveId=(int)$m[1];$q=$pdo->prepare("UPDATE lives SET status='ended' WHERE id=? AND user_id=? AND status='live'");$q->execute([$liveId,$uid]);$pdo->prepare('DELETE FROM live_peers WHERE live_id=?')->execute([$liveId]);$pdo->prepare('DELETE FROM live_signals WHERE live_id=?')->execute([$liveId]);echo json_encode(['ok'=>$q->rowCount()>0]);exit;
  }
}

/**
 * Dispatch Connect's regional chat and WebRTC ICE configuration routes.
 */
function ben_dispatch_connect_aux_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input,
  array $query
): void {
  if ($path === 'live/ice-servers') {
    ben_require_live_broadcasting_enabled();
  }
if ($path === 'regional/messages' && $method === 'GET') { $viewer=ben_require_user_id($pdo); $rid=(int)($query['room_id']??0); $q=$pdo->prepare('SELECT rm.*,u.username,u.avatar_url FROM regional_messages rm LEFT JOIN users u ON u.id=rm.user_id WHERE rm.room_id=? AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=? AND b.blocked_id=rm.user_id) OR (b.blocker_id=rm.user_id AND b.blocked_id=?)) ORDER BY rm.id DESC LIMIT 100');$q->execute([$rid,$viewer,$viewer]);echo json_encode(array_reverse($q->fetchAll()));exit; }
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

if ($path === 'live/ice-servers' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    ben_json(['ok' => true] + ben_live_ice_server_configuration($uid));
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
