<?php
declare(strict_types=1);

require_once __DIR__ . '/search.php';

/**
 * Dispatch BEN Social endpoints.
 *
 * User search/profile, relationship lists, profile updates and follow actions
 * stay compatible with the existing public paths and JSON payloads.
 */
function ben_dispatch_social_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input,
  array $query
): void {
if ($path === 'users/profile' && $method === 'POST') {
    $uid=ben_require_user_id($pdo); $username=trim((string)($input['username']??'')); $bio=trim((string)($input['bio']??'')); $avatar=trim((string)($input['avatar_url']??'')); $bioFont=trim((string)($input['bio_font']??'default')); $bioColor=(int)($input['bio_color']??12307199);
    if ($uid<=0 || strlen($username)<3) { http_response_code(422); echo json_encode(['ok'=>false,'message'=>'Geçerli kullanıcı adı gerekli.']); exit; }
    try { $st=$pdo->prepare('UPDATE users SET username=?, bio=?, avatar_url=?, bio_font=?, bio_color=? WHERE id=?'); $st->execute([$username,$bio,$avatar,$bioFont,$bioColor,$uid]); } catch (Throwable $e) { http_response_code(409); echo json_encode(['ok'=>false,'message'=>'Kullanıcı adı kullanılıyor.']); exit; }
    $st=$pdo->prepare('SELECT id,username,email,xp,coins,bio,avatar_url,bio_font,bio_color,created_at FROM users WHERE id=?'); $st->execute([$uid]); echo json_encode(['ok'=>true,'user'=>$st->fetch()]); exit;
  }
  if ($path === 'users/followers' && $method === 'GET') { $uid=(int)($query['user_id']??0); $st=$pdo->prepare('SELECT u.id,u.username,u.bio,u.avatar_url FROM users u JOIN follows f ON f.follower_id=u.id WHERE f.following_id=? ORDER BY f.created_at DESC'); $st->execute([$uid]); echo json_encode($st->fetchAll()); exit; }
  if ($path === 'users/following' && $method === 'GET') { $uid=(int)($query['user_id']??0); $st=$pdo->prepare('SELECT u.id,u.username,u.bio,u.avatar_url FROM users u JOIN follows f ON f.following_id=u.id WHERE f.follower_id=? ORDER BY f.created_at DESC'); $st->execute([$uid]); echo json_encode($st->fetchAll()); exit; }

if ($path === 'users' && $method === 'GET') {
    $viewerId = ben_optional_user_id($pdo);
    $searchIdentity = $viewerId > 0
      ? 'user:' . $viewerId
      : 'ip:' . hash('sha256', (string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    ben_enforce_rate_limit($pdo, 'user-search:' . $searchIdentity, 120, 60);
    $q = trim((string)($query['q'] ?? ''));
    echo json_encode(ben_social_search_users($pdo, $q, $viewerId));
    exit;
  }
  if (preg_match('#^users/(\d+)$#',$path,$m) && $method==='GET') {
    $targetId=(int)$m[1];
    $s=$pdo->prepare('SELECT id,username,xp,coins,bio,avatar_url,bio_font,bio_color,created_at FROM users WHERE id=?');
    $s->execute([$targetId]); $u=$s->fetch();
    if (!$u) { http_response_code(404); echo json_encode(['ok'=>false,'message'=>'Kullanıcı bulunamadı']); exit; }
    $f=$pdo->prepare('SELECT COUNT(*) FROM follows WHERE following_id=?'); $f->execute([$targetId]); $u['followers']=(int)$f->fetchColumn();
    $f=$pdo->prepare('SELECT COUNT(*) FROM follows WHERE follower_id=?'); $f->execute([$targetId]); $u['following']=(int)$f->fetchColumn();
    $viewer=ben_optional_user_id($pdo);
    if($viewer===$targetId){$email=$pdo->prepare('SELECT email FROM users WHERE id=?');$email->execute([$targetId]);$u['email']=$email->fetchColumn()?:null;}
    $f=$pdo->prepare('SELECT 1 FROM follows WHERE follower_id=? AND following_id=?'); $f->execute([$viewer,$targetId]); $u['following_me']=(bool)$f->fetchColumn();
    echo json_encode($u); exit;
  }

if ($path === 'follow' && $method === 'POST') {
    $from=ben_require_user_id($pdo); $to=(int)($input['following_id']??0);
    if ($from === $to || $to <= 0) { ben_error('Geçerli bir kullanıcı seçmelisin.',422,'INVALID_FOLLOW_TARGET'); }
    $exists=$pdo->prepare('SELECT 1 FROM users WHERE id=?'); $exists->execute([$to]);
    if(!$exists->fetchColumn()){ben_error('Kullanıcı bulunamadı.',404,'USER_NOT_FOUND');}
    $blocked=$pdo->prepare('SELECT 1 FROM user_blocks WHERE (blocker_id=? AND blocked_id=?) OR (blocker_id=? AND blocked_id=?)'); $blocked->execute([$from,$to,$to,$from]);
    if($blocked->fetchColumn()){ben_error('Engellenen kullanıcılar birbirini takip edemez.',403,'USER_BLOCKED');}
    $e=$pdo->prepare('SELECT 1 FROM follows WHERE follower_id=? AND following_id=?'); $e->execute([$from,$to]);
    if ($e->fetchColumn()) { $s=$pdo->prepare('DELETE FROM follows WHERE follower_id=? AND following_id=?'); $s->execute([$from,$to]); $active=false; }
    else { $s=$pdo->prepare('INSERT INTO follows(follower_id,following_id) VALUES(?,?)'); $s->execute([$from,$to]); $active=true; $n=$pdo->prepare("INSERT INTO notifications(user_id,type,text,target_type,target_id,actor_user_id) VALUES(?,?,?,?,?,?)"); $who=$pdo->prepare('SELECT username FROM users WHERE id=?'); $who->execute([$from]); $name=(string)$who->fetchColumn(); $n->execute([$to,'follow',$name.' seni takip etti.','user',$from,$from]); }
    echo json_encode(['ok'=>true,'active'=>$active]); exit;
  }
}

/**
 * Dispatch BEN Social comment and reply endpoints.
 * Memory visibility, owner checks, rate limits and nested reply behavior remain intact.
 */
function ben_dispatch_social_comment_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input
): void {
if (preg_match('#^memories/(\d+)/comments$#',$path,$m) && $method==='GET') {
    $mid=(int)$m[1]; $viewer=ben_optional_user_id($pdo);
    $visible=$pdo->prepare("SELECT 1 FROM memories m WHERE m.id=? AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP) AND (m.privacy='public' OR m.user_id=? OR (m.privacy='followers' AND EXISTS(SELECT 1 FROM follows f WHERE f.follower_id=? AND f.following_id=m.user_id))) AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=? AND b.blocked_id=m.user_id) OR (b.blocker_id=m.user_id AND b.blocked_id=?))");
    $visible->execute([$mid,$viewer,$viewer,$viewer,$viewer]);
    if(!$visible->fetchColumn()){ben_error('Anı bulunamadı veya görüntüleme yetkin yok.',404,'MEMORY_NOT_FOUND');}
    $s=$pdo->prepare('SELECT c.id,c.memory_id,c.user_id,c.parent_comment_id,c.body,c.updated_at,u.username,u.avatar_url,(SELECT COUNT(*) FROM comment_likes cl WHERE cl.comment_id=c.id) AS likes_count,EXISTS(SELECT 1 FROM comment_likes cl WHERE cl.comment_id=c.id AND cl.user_id=?) AS liked FROM comments c LEFT JOIN users u ON u.id=c.user_id WHERE c.memory_id=? AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=? AND b.blocked_id=c.user_id) OR (b.blocker_id=c.user_id AND b.blocked_id=?)) ORDER BY c.id ASC');
    $s->execute([$viewer,$mid,$viewer,$viewer]); echo json_encode($s->fetchAll()); exit;
  }
  if (preg_match('#^comments/(\d+)/like$#', $path, $m) && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'comment-like-user:'.$uid, 300, 3600);
    try {
      $result = ben_toggle_comment_like($pdo, (int)$m[1], $uid);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      ben_error($error->getMessage(), $status, $status === 404 ? 'COMMENT_NOT_FOUND' : 'COMMENT_LIKE_FORBIDDEN');
    }
    ben_json(['ok'=>true] + $result);
  }
  if ($path === 'comments' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'comments-user:'.$uid, 80, 3600);
    $mid = (int)($input['memory_id'] ?? 0);
    $body = trim((string)($input['body'] ?? ''));
    $parentCommentId = isset($input['parent_comment_id']) ? (int)$input['parent_comment_id'] : null;
    if ($parentCommentId === 0) $parentCommentId = null;
    try {
      $commentId = ben_create_comment($pdo, $mid, $uid, $body, $parentCommentId);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 422;
      $code = match ($status) {
        403 => 'COMMENT_REPLY_FORBIDDEN',
        404 => 'MEMORY_OR_COMMENT_NOT_FOUND',
        default => 'INVALID_COMMENT',
      };
      ben_error($error->getMessage(), $status, $code);
    }
    ben_json(['ok'=>true,'id'=>$commentId,'parent_comment_id'=>$parentCommentId]);
  }
  if (preg_match('#^comments/(\\d+)/edit$#', $path, $m) && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    $commentId = (int)$m[1];
    $body = trim((string)($input['body'] ?? ''));
    if ($body === '' || strlen($body) > 5000) {
      ben_error('Yorum 1-5000 karakter arasında olmalı.', 422, 'INVALID_COMMENT');
    }
    $owner = $pdo->prepare('SELECT user_id FROM comments WHERE id=?');
    $owner->execute([$commentId]);
    $ownerId = $owner->fetchColumn();
    if ($ownerId === false) ben_error('Yorum bulunamadı.', 404, 'COMMENT_NOT_FOUND');
    if ((int)$ownerId !== $uid) ben_error('Bu yorumu düzenleme yetkin yok.', 403, 'COMMENT_FORBIDDEN');
    $pdo->prepare('UPDATE comments SET body=?,updated_at=CURRENT_TIMESTAMP WHERE id=? AND user_id=?')
      ->execute([$body,$commentId,$uid]);
    ben_ok();
  }
  if (preg_match('#^comments/(\\d+)$#', $path, $m) && $method === 'DELETE') {
    $uid = ben_require_user_id($pdo);
    $commentId = (int)$m[1];
    $owner = $pdo->prepare('SELECT id FROM comments WHERE id=? AND user_id=?');
    $owner->execute([$commentId, $uid]);
    if (!$owner->fetchColumn()) ben_error('Yorum bulunamadı veya silme yetkin yok.', 404, 'COMMENT_NOT_FOUND');
    $pdo->beginTransaction();
    try {
      $children = $pdo->prepare('SELECT id FROM comments WHERE parent_comment_id=?');
      $children->execute([$commentId]);
      foreach ($children->fetchAll(PDO::FETCH_COLUMN) as $childId) {
        $pdo->prepare('DELETE FROM comment_likes WHERE comment_id=?')->execute([(int)$childId]);
        $pdo->prepare('DELETE FROM comments WHERE id=?')->execute([(int)$childId]);
      }
      $pdo->prepare('DELETE FROM comment_likes WHERE comment_id=?')->execute([$commentId]);
      $pdo->prepare('DELETE FROM comments WHERE id=? AND user_id=?')->execute([$commentId, $uid]);
      $pdo->commit();
      ben_ok();
    } catch (Throwable $error) {
      if ($pdo->inTransaction()) $pdo->rollBack();
      ben_error('Yorum ve yanıtları silinemedi.', 500, 'COMMENT_DELETE_FAILED');
    }
  }
}

/**
 * Dispatch profile progression: XP, level, counters and achievement badges.
 * The /rank response schema is intentionally preserved for existing clients.
 */
function ben_dispatch_social_progress_routes(
  PDO $pdo,
  string $path,
  string $method
): void {
if ($path === 'rank' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    $query = $pdo->prepare(
      "SELECT
        (SELECT COUNT(*) FROM memories WHERE user_id=? AND post_type!='story') memories,
        (SELECT COUNT(*) FROM memories WHERE user_id=? AND post_type='story') stories,
        (SELECT COUNT(*) FROM comments WHERE user_id=?) comments,
        (SELECT COUNT(*) FROM memory_likes WHERE user_id=?) likes,
        (SELECT COUNT(*) FROM follows WHERE follower_id=?) following,
        (SELECT COUNT(*) FROM regional_messages WHERE user_id=?) regional_messages,
        (SELECT COUNT(*) FROM lives WHERE user_id=?) lives,
        (SELECT COUNT(*) FROM live_chat_messages WHERE user_id=?) live_chat_messages"
    );
    $query->execute([$uid,$uid,$uid,$uid,$uid,$uid,$uid,$uid]);
    $counts = $query->fetch(PDO::FETCH_ASSOC) ?: [];
    foreach ($counts as $key => $value) $counts[$key] = (int)$value;

    $xp = $counts['memories'] * 100
      + $counts['stories'] * 40
      + $counts['comments'] * 15
      + $counts['likes'] * 5
      + $counts['following'] * 10
      + $counts['regional_messages'] * 8
      + $counts['lives'] * 50
      + $counts['live_chat_messages'] * 3;
    $level = max(1, (int)floor($xp / 500) + 1);
    $baseXp = ($level - 1) * 500;
    $nextXp = $level * 500;

    $definitions = [
      ['id'=>'first_memory','name'=>'İlk Anı','description'=>'İlk kalıcı anını paylaş.','count'=>'memories','target'=>1],
      ['id'=>'memory_10','name'=>'Anı Avcısı','description'=>'10 anı oluştur.','count'=>'memories','target'=>10],
      ['id'=>'memory_50','name'=>'Anı Mimarı','description'=>'50 anı oluştur.','count'=>'memories','target'=>50],
      ['id'=>'first_story','name'=>'İlk Story','description'=>'İlk Story paylaşımını yap.','count'=>'stories','target'=>1],
      ['id'=>'first_comment','name'=>'Sohbete Katıl','description'=>'İlk yorumunu yaz.','count'=>'comments','target'=>1],
      ['id'=>'comment_25','name'=>'Topluluk Sesi','description'=>'25 yorum yaz.','count'=>'comments','target'=>25],
      ['id'=>'local_voice','name'=>'Bölge Sesi','description'=>'10 bölgesel mesaj paylaş.','count'=>'regional_messages','target'=>10],
      ['id'=>'first_live','name'=>'Canlı Başlangıç','description'=>'İlk canlı yayınını başlat.','count'=>'lives','target'=>1],
      ['id'=>'live_5','name'=>'Yayıncı','description'=>'5 canlı yayın başlat.','count'=>'lives','target'=>5],
      ['id'=>'explorer_10','name'=>'Kaşif','description'=>'10 kullanıcıyı takip et.','count'=>'following','target'=>10],
    ];
    $badges = [];
    $earnedCount = 0;
    foreach ($definitions as $definition) {
      $current = (int)($counts[$definition['count']] ?? 0);
      $target = (int)$definition['target'];
      $earned = $current >= $target;
      if ($earned) $earnedCount++;
      $badges[] = $definition + [
        'current' => $current,
        'earned' => $earned,
        'progress' => min(1, max(0, $current / max(1, $target))),
      ];
    }

    ben_json([
      'ok' => true,
      'xp' => $xp,
      'level' => $level,
      'base_xp' => $baseXp,
      'next_xp' => $nextXp,
      'progress' => min(1, max(0, ($xp - $baseXp) / 500)),
      'counts' => $counts,
      'badges' => $badges,
      'earned_badges' => $earnedCount,
      'total_badges' => count($badges),
      'xp_breakdown' => [
        'memories' => $counts['memories'] * 100,
        'stories' => $counts['stories'] * 40,
        'comments' => $counts['comments'] * 15,
        'likes' => $counts['likes'] * 5,
        'following' => $counts['following'] * 10,
        'regional_messages' => $counts['regional_messages'] * 8,
        'lives' => $counts['lives'] * 50,
        'live_chat_messages' => $counts['live_chat_messages'] * 3,
      ],
    ]);
  }
}
