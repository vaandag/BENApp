<?php
declare(strict_types=1);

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
    $q=trim((string)($query['q']??''));
    $s=$pdo->prepare('SELECT id,username,avatar_url,xp,coins,created_at FROM users WHERE username LIKE ? ORDER BY username LIMIT 30');
    $s->execute(['%'.$q.'%']);
    echo json_encode($s->fetchAll()); exit;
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
