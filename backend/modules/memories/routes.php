<?php
declare(strict_types=1);

require_once __DIR__ . '/../trust/content_filter.php';
require_once __DIR__ . '/../trust/media_moderation.php';

require_once __DIR__ . '/map_discovery.php';
require_once __DIR__ . '/collections.php';

/**
 * Build the visibility clause for a feed scope. Liked content is always
 * filtered by the authenticated viewer's own memory_likes rows first.
 */
function ben_memory_feed_scope_sql(int $uid, string $scope): string {
  if ($scope === 'following') {
    // Following is strictly about followed accounts; the viewer's own posts
    // remain in Discover and must never leak into this feed.
    return " AND m.user_id <> $uid AND m.privacy IN ('public','followers') AND EXISTS (SELECT 1 FROM follows f WHERE f.follower_id=$uid AND f.following_id=m.user_id)";
  }

  $visible = " AND (m.privacy='public' OR m.user_id=$uid OR (m.privacy='followers' AND EXISTS (SELECT 1 FROM follows f WHERE f.follower_id=$uid AND f.following_id=m.user_id)))";
  if ($scope === 'liked') {
    return " AND EXISTS (SELECT 1 FROM memory_likes liked_by_me WHERE liked_by_me.memory_id=m.id AND liked_by_me.user_id=$uid)" . $visible;
  }

  return $visible;
}

/**
 * Validate the current device location required by every map/feed publication.
 *
 * @return array{lat:float,lng:float,location_accuracy:float,location_captured_at:string}
 */
function ben_memory_validate_world_location(array $input, int $now): array {
  $lat = $input['lat'] ?? null;
  $lng = $input['lng'] ?? null;
  if (($lat === null) !== ($lng === null) ||
      $lat === null ||
      !is_numeric($lat) ||
      !is_numeric($lng) ||
      !is_finite((float)$lat) ||
      !is_finite((float)$lng) ||
      abs((float)$lat) > 90 ||
      abs((float)$lng) > 180) {
    throw new DomainException(
      'Paylaşım için bulunduğun güncel konum gerekli.',
      422
    );
  }

  $accuracy = $input['location_accuracy'] ?? null;
  if (!is_numeric($accuracy) ||
      !is_finite((float)$accuracy) ||
      (float)$accuracy < 0 ||
      (float)$accuracy > 150) {
    throw new DomainException(
      'Konum doğruluğu yeterli değil. Konumunu yenileyip tekrar dene.',
      422
    );
  }

  $capturedAtValue = $input['location_captured_at'] ?? null;
  $capturedAt = is_string($capturedAtValue)
      ? strtotime($capturedAtValue)
      : false;
  if ($capturedAt === false ||
      $capturedAt > $now + 15 ||
      $now - $capturedAt > 30) {
    throw new DomainException(
      'Konum bilgisi güncel değil. Paylaşmadan önce konumunu yenile.',
      422
    );
  }

  return [
    'lat' => (float)$lat,
    'lng' => (float)$lng,
    'location_accuracy' => (float)$accuracy,
    'location_captured_at' => gmdate('Y-m-d H:i:s', $capturedAt),
  ];
}

/**
 * Dispatch BEN Memory feed, detail, create, edit, delete and reactions.
 * Visibility, expiry, idempotency, owner checks and API payloads stay intact.
 */
function ben_dispatch_memory_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input,
  array $query,
  string $privateMediaDir
): void {
  ben_dispatch_collection_routes($pdo, $path, $method, $input, $query);
if ($path === 'memories/map-density' && $method === 'GET') {
    $uid = ben_optional_user_id($pdo);
    $remoteAddress = trim((string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    $ipIdentity = hash('sha256', $remoteAddress !== '' ? $remoteAddress : 'unknown');
    ben_enforce_rate_limit($pdo, 'memory-map-density-ip:' . $ipIdentity, 120, 60);
    if ($uid > 0) {
      ben_enforce_rate_limit($pdo, 'memory-map-density-user:' . $uid, 90, 60);
    }

    try {
      $density = ben_memory_map_density($pdo, $uid, $query);
    } catch (DomainException $error) {
      http_response_code(422);
      echo json_encode([
        'ok' => false,
        'message' => $error->getMessage(),
        'code' => 'INVALID_MAP_DENSITY_QUERY',
      ]);
      exit;
    }

    echo json_encode(['ok' => true] + $density, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
  }

  if ($path === 'memories/map' && $method === 'GET') {
    $uid = ben_optional_user_id($pdo);
    $remoteAddress = trim((string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    $ipIdentity = hash('sha256', $remoteAddress !== '' ? $remoteAddress : 'unknown');
    ben_enforce_rate_limit($pdo, 'memory-map-ip:' . $ipIdentity, 180, 60);
    if ($uid > 0) {
      ben_enforce_rate_limit($pdo, 'memory-map-user:' . $uid, 120, 60);
    }

    try {
      $page = ben_memory_map_discover($pdo, $uid, $query);
    } catch (DomainException $error) {
      http_response_code(422);
      echo json_encode([
        'ok' => false,
        'message' => $error->getMessage(),
        'code' => 'INVALID_MAP_QUERY',
      ]);
      exit;
    }

    echo json_encode(['ok' => true] + $page, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
  }

  if ($path === 'memories' && $method === 'GET') {
    $uid=ben_optional_user_id($pdo);
    $scope=trim((string)($query['scope']??'discover'));
    $limit=max(1,min(100,(int)($query['limit']??50)));
    $beforeId=max(0,(int)($query['before_id']??0));
    $where="(m.expires_at IS NULL OR m.expires_at > CURRENT_TIMESTAMP)";
    if($beforeId>0){$where.=" AND m.id < $beforeId";}
    $where .= " AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$uid AND b.blocked_id=m.user_id) OR (b.blocker_id=m.user_id AND b.blocked_id=$uid))";
    if ($scope === 'liked' && $uid <= 0) {
      ben_error('Beğenilerini görmek için giriş yapmalısın.', 401, 'AUTH_REQUIRED');
    }
    $where .= ben_memory_feed_scope_sql($uid, $scope);
    $requestedUserId=(int)($query['user_id']??0);
    if($requestedUserId>0){$where.=" AND m.user_id=$requestedUserId";}
    if($scope==='journal'){
      if($requestedUserId<=0 || $requestedUserId!==$uid){ben_error('Günlük kayıtlarına erişim yetkin yok.',403,'JOURNAL_FORBIDDEN');}
      $where .= " AND m.entry_format='journal'";
    } else {
      $where .= " AND m.entry_format='post'";
    }
    $searchQuery=trim((string)($query['q']??''));
    if(strlen($searchQuery)>80){$searchQuery=substr($searchQuery,0,80);}
    $tagSearchQuery=ltrim($searchQuery,'#');
    if($tagSearchQuery===''){$tagSearchQuery=$searchQuery;}
    if($searchQuery!==''){
      $where.=" AND (
        instr(lower(COALESCE(m.title,'')),lower(?))>0
        OR instr(lower(COALESCE(m.body,'')),lower(?))>0
        OR instr(lower(COALESCE(m.tags,'')),lower(?))>0
        OR instr(lower(COALESCE(u.username,'')),lower(?))>0
      )";
    }
    $sql="SELECT m.*,u.username AS username,u.avatar_url AS avatar_url,(SELECT COUNT(*) FROM memory_likes l WHERE l.memory_id=m.id) AS likes_count,(SELECT COUNT(*) FROM memory_saves s WHERE s.memory_id=m.id) AS saves_count,(SELECT COUNT(*) FROM comments c WHERE c.memory_id=m.id) AS comments_count FROM memories m LEFT JOIN users u ON u.id=m.user_id WHERE $where ORDER BY m.id DESC LIMIT $limit";
    $statement=$pdo->prepare($sql);
    $statement->execute($searchQuery!==''?[$searchQuery,$searchQuery,$tagSearchQuery,$searchQuery]:[]);
    $rows=$statement->fetchAll();
    $likeStmt=$pdo->prepare('SELECT 1 FROM memory_likes WHERE memory_id=? AND user_id=?');
    $saveStmt=$pdo->prepare('SELECT 1 FROM memory_saves WHERE memory_id=? AND user_id=?');
    foreach ($rows as &$r) {
      $likeStmt->execute([(int)$r['id'],$uid]); $r['liked']=(bool)$likeStmt->fetchColumn();
      $saveStmt->execute([(int)$r['id'],$uid]); $r['saved']=(bool)$saveStmt->fetchColumn();
    }
    echo json_encode($rows); exit;
  }
  if (preg_match('#^memories/(\\d+)$#',$path,$m) && $method==='GET') {
    $memoryId = (int)$m[1];
    $uid = (int)ben_optional_user_id($pdo);
    $statement = $pdo->prepare(
      "SELECT m.*,u.username AS username,u.avatar_url AS avatar_url,
              (SELECT COUNT(*) FROM memory_likes l WHERE l.memory_id=m.id) AS likes_count,
              (SELECT COUNT(*) FROM memory_saves s WHERE s.memory_id=m.id) AS saves_count,
              (SELECT COUNT(*) FROM comments c WHERE c.memory_id=m.id) AS comments_count
       FROM memories m
       LEFT JOIN users u ON u.id=m.user_id
       WHERE m.id=?
         AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)
         AND (m.privacy='public' OR m.user_id=? OR
           (m.privacy='followers' AND EXISTS(
             SELECT 1 FROM follows f WHERE f.follower_id=? AND f.following_id=m.user_id
           )))
         AND NOT EXISTS(
           SELECT 1 FROM user_blocks b
           WHERE (b.blocker_id=? AND b.blocked_id=m.user_id)
              OR (b.blocker_id=m.user_id AND b.blocked_id=?)
         )"
    );
    $statement->execute([$memoryId,$uid,$uid,$uid,$uid]);
    $memory = $statement->fetch(PDO::FETCH_ASSOC);
    if (!$memory) ben_error('Anı bulunamadı veya görüntüleme yetkin yok.',404,'MEMORY_NOT_FOUND');

    $like = $pdo->prepare('SELECT 1 FROM memory_likes WHERE memory_id=? AND user_id=?');
    $like->execute([$memoryId,$uid]);
    $memory['liked'] = (bool)$like->fetchColumn();
    $save = $pdo->prepare('SELECT 1 FROM memory_saves WHERE memory_id=? AND user_id=?');
    $save->execute([$memoryId,$uid]);
    $memory['saved'] = (bool)$save->fetchColumn();
    ben_json($memory);
  }
  if ($path === 'memories' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    $clientId = trim((string)($input['client_id'] ?? ''));
    if ($clientId !== '' && strlen($clientId) > 160) {
      ben_error('Anı kimliği çok uzun.', 422, 'INVALID_CLIENT_ID');
    }

    // The client may retry the same memory after a timeout or app resume.
    // A per-user client_id makes the create endpoint idempotent, preventing
    // duplicate memories when a previously accepted request is retried.
    if ($clientId !== '') {
      $existing = $pdo->prepare('SELECT id FROM memories WHERE user_id=? AND client_id=? LIMIT 1');
      $existing->execute([$uid, $clientId]);
      $existingId = $existing->fetchColumn();
      if ($existingId !== false) {
        echo json_encode(['ok' => true, 'id' => (int)$existingId, 'deduplicated' => true]);
        exit;
      }
    }

    $title=trim((string)($input['title']??'Yeni BEN Anısı'));
    $body=(string)($input['body']??'');
    $type=(string)($input['type']??$input['media_type']??'text');
    $privacy=(string)($input['privacy']??'public');
    $postType=(string)($input['post_type']??'memory');
    $textCardStyle=strtolower(trim((string)($input['text_card_style']??'paper')));
    $entryFormat=strtolower(trim((string)($input['entry_format']??'post')));
    $mediaUrl=trim((string)($input['media_url']??''));
    $rawTags=$input['tags']??[];
    if(!is_array($rawTags)||count($rawTags)>12){ben_error('Bir anıya en fazla 12 etiket ekleyebilirsin.',422,'INVALID_MEMORY_TAGS');}
    $tags=[];$seenTags=[];
    foreach($rawTags as $rawTag){
      if(!is_string($rawTag)){ben_error('Etiket biçimi geçersiz.',422,'INVALID_MEMORY_TAGS');}
      $tag=trim(preg_replace('/^#+/u','',$rawTag)??'');
      if($tag==='')continue;
      if(!preg_match('/^[\p{L}\p{N}_-]{1,32}$/u',$tag)){ben_error('Etiketler 1-32 karakter olmalı.',422,'INVALID_MEMORY_TAGS');}
      if ($entryFormat !== 'journal' && $privacy !== 'private') ben_trust_moderation_enforce($tag, 'memory tag');
      $normalized=function_exists('mb_strtolower')?mb_strtolower($tag,'UTF-8'):strtolower($tag);
      if(isset($seenTags[$normalized]))continue;
      $seenTags[$normalized]=true;$tags[]=$normalized;
    }
    $lat=$input['lat']??null;
    $lng=$input['lng']??null;
    if($title===''||strlen($title)>160||strlen($body)>10000){ben_error('Anı başlığı veya metni geçersiz.',422,'INVALID_MEMORY');}
    if ($entryFormat !== 'journal' && $privacy !== 'private') {
      ben_trust_moderation_enforce($title, 'memory title');
      ben_trust_moderation_enforce($body, 'memory body');
    }
    if(!in_array($type,['photo','text','video','music','location'],true)){ben_error('Anı türü geçersiz.',422,'INVALID_MEMORY_TYPE');}
    if(!in_array($privacy,['public','followers','private'],true)){ben_error('Gizlilik seçimi geçersiz.',422,'INVALID_PRIVACY');}
    if(!in_array($postType,['memory','story'],true)){ben_error('Paylaşım türü geçersiz.',422,'INVALID_POST_TYPE');}
    if(!in_array($textCardStyle,['paper','midnight','ocean','rose'],true)){ben_error('Yazı kartı teması geçersiz.',422,'INVALID_TEXT_CARD_STYLE');}
    if(!in_array($entryFormat,['post','journal'],true)){ben_error('Yazı kaydı türü geçersiz.',422,'INVALID_ENTRY_FORMAT');}
    if($entryFormat==='journal' && ($type!=='text' || $postType!=='memory' || $privacy!=='private' || trim($body)==='' || $lat!==null || $lng!==null || $mediaUrl!=='')){
      ben_error('Günlük kaydı yalnızca özel, konumsuz ve metin tabanlı olmalı.',422,'INVALID_JOURNAL_ENTRY');
    }
    $locationAccuracy = null;
    $locationCapturedAt = null;
    if ($entryFormat !== 'journal') {
      try {
        $location = ben_memory_validate_world_location($input, time());
      } catch (DomainException $error) {
        ben_error(
          $error->getMessage(),
          422,
          'CURRENT_LOCATION_REQUIRED'
        );
      }
      $lat = $location['lat'];
      $lng = $location['lng'];
      $locationAccuracy = $location['location_accuracy'];
      $locationCapturedAt = $location['location_captured_at'];
    }
    if($mediaUrl!==''){
      $mediaPath=parse_url($mediaUrl,PHP_URL_PATH);
      if(!is_string($mediaPath)||!preg_match('#/api/media/[A-Za-z0-9._-]{1,200}$#',$mediaPath)){
        ben_error('Medya adresi BEN güvenli medya yoluna ait değil.',422,'INVALID_MEDIA_URL');
      }
      if (!ben_trust_media_asset_is_approved($pdo, $uid, $mediaUrl)) {
        ben_error(
          'Bu medya onaylı güvenlik kontrolünden geçmedi veya sana ait değil.',
          422,
          'MEDIA_NOT_MODERATED'
        );
      }
    }
    $expiresAt=$input['expires_at']??null;
    if($expiresAt!==null && $expiresAt!=='' && strtotime((string)$expiresAt)===false){ben_error('Anı bitiş tarihi geçersiz.',422,'INVALID_EXPIRY');}
    if($postType==='story'){
      // Stories have a server-enforced 24-hour lifetime. Normalize every
      // timestamp to SQLite's sortable datetime format to avoid ISO "T" issues.
      $expiresAt=date('Y-m-d H:i:s',time()+86400);
    } elseif($expiresAt!==null && $expiresAt!=='') {
      $expiresAt=date('Y-m-d H:i:s',strtotime((string)$expiresAt));
    }

    $sql = 'INSERT INTO memories(user_id,client_id,title,body,lat,lng,location_accuracy,location_captured_at,media_type,privacy,post_type,expires_at,media_url,tags,text_card_style,entry_format) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)';
    try {
      $s = $pdo->prepare($sql);
      $s->execute([
        $uid,
        $clientId !== '' ? $clientId : null,
        $title,
        $body,
        $lat,
        $lng,
        $locationAccuracy,
        $locationCapturedAt,
        $type,
        $privacy,
        $postType,
        $expiresAt,
        $mediaUrl,
        json_encode($tags, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES),
        $textCardStyle,
        $entryFormat,
      ]);
    } catch (PDOException $e) {
      // If two retries race, the unique index can reject the second insert.
      // Resolve that race by returning the already-created memory.
      if ($clientId !== '') {
        $existing = $pdo->prepare('SELECT id FROM memories WHERE user_id=? AND client_id=? LIMIT 1');
        $existing->execute([$uid, $clientId]);
        $existingId = $existing->fetchColumn();
        if ($existingId !== false) {
          echo json_encode(['ok' => true, 'id' => (int)$existingId, 'deduplicated' => true]);
          exit;
        }
      }
      throw $e;
    }

    $newMemoryId = (int)$pdo->lastInsertId();
    if ($newMemoryId > 0 &&
        function_exists('ben_world_growth_notify_followed_place_memory')) {
      try {
        $createdPlaceNotifications =
          ben_world_growth_notify_followed_place_memory($pdo, $newMemoryId);
        if ($createdPlaceNotifications > 0 &&
            function_exists('ben_notification_try_dispatch_inline')) {
          // The outbox trigger queues every recipient; the cron worker handles
          // the remainder while this request attempts one immediate delivery.
          ben_notification_try_dispatch_inline($pdo, 1);
        }
      } catch (Throwable $notificationError) {
        // A push failure must never roll back a successfully published memory.
        error_log(
          '[BEN WORLD] Followed-place notification failed: ' .
          get_class($notificationError)
        );
      }
    }

    echo json_encode(['ok' => true, 'id' => $newMemoryId, 'deduplicated' => false]);
    exit;
  }
  
  if (preg_match('#^memories/(\\d+)/edit$#', $path, $m) && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    $memoryId = (int)$m[1];
    try {
      ben_update_memory($pdo, $memoryId, $uid, $input);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error(
        $error->getMessage(),
        $status,
        $status === 404 ? 'MEMORY_NOT_FOUND' : 'INVALID_MEMORY_UPDATE'
      );
    }
    ben_ok(['updated' => true, 'id' => $memoryId]);
  }

  if (preg_match('#^memories/(\d+)$#',$path,$m) && $method==='DELETE') {
    $uid=ben_require_user_id($pdo);
    $memoryId=(int)$m[1];
    $exists=$pdo->prepare('SELECT id,media_url FROM memories WHERE id=? AND user_id=?');
    $exists->execute([$memoryId,$uid]);
    $memoryToDelete=$exists->fetch(PDO::FETCH_ASSOC);
    if(!$memoryToDelete){ben_error('Anı bulunamadı veya silme yetkin yok.',404,'MEMORY_NOT_FOUND');}
    $pdo->beginTransaction();
    try {
      $pdo->prepare('DELETE FROM memory_likes WHERE memory_id=?')->execute([$memoryId]);
      $pdo->prepare('DELETE FROM memory_saves WHERE memory_id=?')->execute([$memoryId]);
      $pdo->prepare('DELETE FROM comment_likes WHERE comment_id IN (SELECT id FROM comments WHERE memory_id=?)')->execute([$memoryId]);
      $pdo->prepare('DELETE FROM comments WHERE memory_id=?')->execute([$memoryId]);
      $pdo->prepare('DELETE FROM memories WHERE id=? AND user_id=?')->execute([$memoryId,$uid]);
      $pdo->commit();
      ben_cleanup_unreferenced_media(
        $pdo,
        (string)($memoryToDelete['media_url'] ?? ''),
        $privateMediaDir
      );
      ben_ok();
    } catch(Throwable $e) {
      if($pdo->inTransaction())$pdo->rollBack();
      ben_error('Anı silinemedi.',500,'MEMORY_DELETE_FAILED');
    }
  }
  if (preg_match('#^memories/(\d+)/(like|save)$#',$path,$m) && $method==='POST') {
    $memoryId=(int)$m[1]; $userId=ben_require_user_id($pdo); $table=$m[2]==='like'?'memory_likes':'memory_saves';
    $visible=$pdo->prepare("SELECT 1 FROM memories m WHERE m.id=? AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP) AND (m.privacy='public' OR m.user_id=? OR (m.privacy='followers' AND EXISTS(SELECT 1 FROM follows f WHERE f.follower_id=? AND f.following_id=m.user_id))) AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=? AND b.blocked_id=m.user_id) OR (b.blocker_id=m.user_id AND b.blocked_id=?))");
    $visible->execute([$memoryId,$userId,$userId,$userId,$userId]);
    if(!$visible->fetchColumn()){ben_error('Anı bulunamadı veya etkileşim yetkin yok.',404,'MEMORY_NOT_FOUND');}
    $exists=$pdo->prepare("SELECT 1 FROM $table WHERE memory_id=? AND user_id=?"); $exists->execute([$memoryId,$userId]);
    if ($exists->fetchColumn()) { $s=$pdo->prepare("DELETE FROM $table WHERE memory_id=? AND user_id=?"); $s->execute([$memoryId,$userId]); $active=false; }
    else { $s=$pdo->prepare("INSERT INTO $table(memory_id,user_id) VALUES(?,?)"); $s->execute([$memoryId,$userId]); $active=true; if ($m[2]==='like') { $owner=$pdo->prepare('SELECT user_id FROM memories WHERE id=?'); $owner->execute([$memoryId]); $to=(int)$owner->fetchColumn(); if ($to && $to!==$userId) { $who=$pdo->prepare('SELECT username FROM users WHERE id=?'); $who->execute([$userId]); $name=(string)$who->fetchColumn(); $pdo->prepare("INSERT INTO notifications(user_id,type,text,target_type,target_id,actor_user_id) VALUES(?,?,?,?,?,?)")->execute([$to,'like',$name.' anını beğendi.','memory',$memoryId,$userId]); } } }
    $count=$pdo->prepare("SELECT COUNT(*) FROM $table WHERE memory_id=?"); $count->execute([$memoryId]);
    if ($m[2] === 'like' && $active && function_exists('ben_notification_try_dispatch_inline')) {
      ben_notification_try_dispatch_inline($pdo, 1);
    }
    echo json_encode(['ok'=>true,'active'=>$active,'count'=>(int)$count->fetchColumn()]); exit;
  }
}
