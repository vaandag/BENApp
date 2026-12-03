<?php
declare(strict_types=1);

require __DIR__ . '/lib/http.php';
require __DIR__ . '/lib/media_access.php';
require __DIR__ . '/db.php';
require __DIR__ . '/lib/auth.php';
require __DIR__ . '/lib/schema.php';
require __DIR__ . '/lib/account_deletion.php';
require __DIR__ . '/lib/comments.php';
require __DIR__ . '/lib/moderation.php';
require __DIR__ . '/lib/messaging.php';
require __DIR__ . '/lib/admin_notifications.php';
require __DIR__ . '/lib/live_sessions.php';
require __DIR__ . '/lib/notifications.php';
require __DIR__ . '/lib/notification_engine.php';
require __DIR__ . '/lib/coins.php';
require __DIR__ . '/lib/memories.php';

$requestId = ben_bootstrap_http();
if ($_SERVER['REQUEST_METHOD'] === 'OPTIONS') {
  http_response_code(204);
  exit;
}

$path = trim(parse_url($_SERVER['REQUEST_URI'], PHP_URL_PATH), '/');
$path = preg_replace('#^api/?#', '', $path);
$method = $_SERVER['REQUEST_METHOD'];
$input = json_decode(file_get_contents('php://input'), true) ?: [];

try {
  $pdo = db();
  ben_migrate($pdo);

  // Migrate any legacy public media files into storage outside the web root.
  $privateMediaDir = dirname(__DIR__) . '/storage/media';
  $legacyMediaDir = __DIR__ . '/uploads/media';
  if (is_dir($legacyMediaDir) && (!is_dir($privateMediaDir) && @mkdir($privateMediaDir, 0775, true) || is_dir($privateMediaDir))) {
    foreach (new DirectoryIterator($legacyMediaDir) as $legacyFile) {
      if ($legacyFile->isDot() || !$legacyFile->isFile()) continue;
      $destination = $privateMediaDir . '/' . basename($legacyFile->getFilename());
      if (!is_file($destination)) {
        @rename($legacyFile->getPathname(), $destination);
        if (!is_file($destination) && @copy($legacyFile->getPathname(), $destination)) {
          if (filesize($destination) === $legacyFile->getSize()) @unlink($legacyFile->getPathname());
        }
      } else {
        // Remove duplicate public copies after the private copy is confirmed.
        if (filesize($destination) === $legacyFile->getSize()) @unlink($legacyFile->getPathname());
      }
    }
  }
  // Old app versions persisted public upload URLs in the memories table.
  $pdo->exec("UPDATE memories SET media_url=REPLACE(media_url,'/uploads/media/','/api/media/') WHERE media_url LIKE '%/uploads/media/%'");

  if (preg_match('#^media/([A-Za-z0-9._-]{1,200})$#', $path, $mediaMatch) && $method === 'GET') {
    $viewerId = ben_require_user_id($pdo);
    $filename = basename($mediaMatch[1]);
    $mediaPath = '/api/media/' . $filename;
    if (!ben_media_is_visible($pdo, $mediaPath, $viewerId)) {
      ben_error('Medya bulunamadı veya görüntüleme yetkin yok.',404,'MEDIA_NOT_FOUND');
    }

    $mediaFile = $privateMediaDir . '/' . $filename;
    if (!is_file($mediaFile) || !is_readable($mediaFile)) ben_error('Medya dosyası bulunamadı.',404,'MEDIA_NOT_FOUND');
    $mime = ben_detect_mime($mediaFile) ?: 'application/octet-stream';
    $size = filesize($mediaFile);
    if ($size === false) ben_error('Medya dosyası okunamadı.',500,'MEDIA_READ_FAILED');

    header_remove('Content-Type');
    header('Content-Type: ' . $mime);
    header('X-Content-Type-Options: nosniff');
    header('Cache-Control: private, no-store');
    header('Accept-Ranges: bytes');

    $start = 0;
    $end = $size - 1;
    $range = $_SERVER['HTTP_RANGE'] ?? '';
    if ($range !== '' && preg_match('/bytes=(\\d*)-(\\d*)/', $range, $rangeMatch)) {
      if ($rangeMatch[1] === '' && $rangeMatch[2] !== '') {
        $suffix = (int)$rangeMatch[2];
        $start = max(0, $size - $suffix);
      } else {
        $start = (int)$rangeMatch[1];
        if ($rangeMatch[2] !== '') $end = min($end, (int)$rangeMatch[2]);
      }
      if ($start > $end || $start >= $size) {
        http_response_code(416);
        header('Content-Range: bytes */' . $size);
        exit;
      }
      http_response_code(206);
      header("Content-Range: bytes $start-$end/$size");
    }
    $length = max(0, $end - $start + 1);
    header('Content-Length: ' . $length);
    $handle = fopen($mediaFile, 'rb');
    if ($handle === false) ben_error('Medya dosyası açılamadı.',500,'MEDIA_READ_FAILED');
    fseek($handle, $start);
    $remaining = $length;
    while ($remaining > 0 && !feof($handle)) {
      $chunk = fread($handle, min(1024 * 1024, $remaining));
      if ($chunk === false || $chunk === '') break;
      echo $chunk;
      $remaining -= strlen($chunk);
    }
    fclose($handle);
    exit;
  }

  if ($path === 'health' || $path === '') { echo json_encode(['ok'=>true,'service'=>'BEN API','version'=>'200']); exit; }
  if ($path === 'account/delete' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    $password = (string)($input['password'] ?? '');
    $check = $pdo->prepare('SELECT password_hash FROM users WHERE id=?');
    $check->execute([$uid]);
    $hash = $check->fetchColumn();
    if (!is_string($hash) || !password_verify($password, $hash)) {
      ben_error('Şifren doğru değil.', 403, 'PASSWORD_CONFIRMATION_FAILED');
    }

    ben_delete_account_data(
      $pdo,
      $uid,
      __DIR__ . '/uploads/avatars',
      dirname(__DIR__) . '/storage/media'
    );
    ben_ok(['deleted'=>true]);
  }
  if (preg_match('#^users/(\\d+)/block$#', $path, $m) && in_array($method, ['POST','DELETE'], true)) {
    $uid = ben_require_user_id($pdo);
    $target = (int)$m[1];
    if ($target <= 0 || $target === $uid) ben_error('Kendini engelleyemezsin.', 422, 'INVALID_BLOCK_TARGET');
    $exists = $pdo->prepare('SELECT 1 FROM users WHERE id=?');
    $exists->execute([$target]);
    if (!$exists->fetchColumn()) ben_error('Kullanıcı bulunamadı.', 404, 'USER_NOT_FOUND');
    if ($method === 'POST') {
      $pdo->prepare('INSERT OR IGNORE INTO user_blocks(blocker_id,blocked_id) VALUES(?,?)')->execute([$uid,$target]);
      $pdo->prepare('DELETE FROM follows WHERE (follower_id=? AND following_id=?) OR (follower_id=? AND following_id=?)')->execute([$uid,$target,$target,$uid]);
      ben_ok(['blocked'=>true]);
    }
    $pdo->prepare('DELETE FROM user_blocks WHERE blocker_id=? AND blocked_id=?')->execute([$uid,$target]);
    ben_ok(['blocked'=>false]);
  }
  if ($path === 'blocks' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    $q = $pdo->prepare('SELECT u.id,u.username,u.avatar_url,b.created_at FROM user_blocks b JOIN users u ON u.id=b.blocked_id WHERE b.blocker_id=? ORDER BY b.created_at DESC');
    $q->execute([$uid]);
    ben_json($q->fetchAll());
  }
  if ($path === 'reports' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'reports-user:'.$uid, 20, 3600);
    $type = trim((string)($input['target_type'] ?? ''));
    $target = (int)($input['target_id'] ?? 0);
    $reason = trim((string)($input['reason'] ?? ''));
    $details = trim((string)($input['details'] ?? ''));
    $allowedReasons = ['spam','harassment','hate','nudity','violence','self_harm','false_information','copyright','other'];
    if (!in_array($type, ['user','memory','comment','live'], true) || $target <= 0 || !in_array($reason, $allowedReasons, true) || strlen($details) > 2000) {
      ben_error('Şikâyet bilgileri geçersiz.', 422, 'INVALID_REPORT');
    }
    $tables = ['user'=>'users','memory'=>'memories','comment'=>'comments','live'=>'lives'];
    $check = $pdo->prepare('SELECT 1 FROM '.$tables[$type].' WHERE id=?');
    $check->execute([$target]);
    if (!$check->fetchColumn()) ben_error('Şikâyet edilen içerik bulunamadı.', 404, 'REPORT_TARGET_NOT_FOUND');
    $pdo->prepare('INSERT INTO content_reports(reporter_id,target_type,target_id,reason,details) VALUES(?,?,?,?,?)')->execute([$uid,$type,$target,$reason,$details]);
    ben_ok(['report_id'=>(int)$pdo->lastInsertId()]);
  }
  if ($path === 'admin/status' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    ben_json(['is_admin'=>ben_is_admin_user($uid)]);
  }
  if ($path === 'admin/users' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    if (!ben_is_admin_user($uid)) ben_error('Yönetici yetkisi gerekli.', 403, 'ADMIN_REQUIRED');
    ben_enforce_rate_limit($pdo, 'admin-user-search:'.$uid, 120, 3600);
    $query = trim((string)($_GET['q'] ?? ''));
    if (strlen($query) < 2 || strlen($query) > 40) ben_json([]);
    ben_json(ben_admin_search_users($pdo, $query));
  }
  if ($path === 'admin/notifications' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    if (!ben_is_admin_user($uid)) ben_error('Yönetici yetkisi gerekli.', 403, 'ADMIN_REQUIRED');
    ben_enforce_rate_limit($pdo, 'admin-announcement-history:'.$uid, 120, 3600);
    $limit = max(1, min(100, (int)($_GET['limit'] ?? 50)));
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
  if ($path === 'admin/reports' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    if (!ben_is_admin_user($uid)) ben_error('Yönetici yetkisi gerekli.', 403, 'ADMIN_REQUIRED');
    $status = trim((string)($_GET['status'] ?? 'open'));
    if (!in_array($status, ['open','resolved','rejected'], true)) $status = 'open';
    ben_json(ben_admin_report_rows($pdo, $status));
  }
  if (preg_match('#^admin/reports/(\\d+)/resolve$#', $path, $m) && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    if (!ben_is_admin_user($uid)) ben_error('Yönetici yetkisi gerekli.', 403, 'ADMIN_REQUIRED');
    $status = trim((string)($input['status'] ?? 'resolved'));
    if (!in_array($status, ['resolved','rejected'], true)) ben_error('Geçersiz moderasyon durumu.', 422, 'INVALID_REPORT_STATUS');
    $q = $pdo->prepare("UPDATE content_reports SET status=?,reviewed_by=?,reviewed_at=CURRENT_TIMESTAMP WHERE id=? AND status='open'");
    $q->execute([$status,$uid,(int)$m[1]]);
    if ($q->rowCount() === 0) ben_error('Açık şikâyet bulunamadı.', 404, 'REPORT_NOT_FOUND');
    ben_ok();
  }
  if ($path === 'auth/me' && $method === 'GET') {
    $h=$_SERVER['HTTP_AUTHORIZATION']??'';
    if (!preg_match('/Bearer\s+(.+)/i',$h,$mm)) { http_response_code(401); echo json_encode(['ok'=>false,'message'=>'Oturum gerekli.']); exit; }
    $st=$pdo->prepare('SELECT user_id FROM sessions WHERE token=? AND expires_at>CURRENT_TIMESTAMP'); $st->execute([trim($mm[1])]); $uid=(int)$st->fetchColumn();
    if (!$uid) { http_response_code(401); echo json_encode(['ok'=>false,'message'=>'Oturum süresi dolmuş.']); exit; }
    $st=$pdo->prepare('SELECT id,username,email,xp,coins,bio,avatar_url,bio_font,bio_color,created_at FROM users WHERE id=?'); $st->execute([$uid]); $u=$st->fetch(); echo json_encode(['ok'=>true,'user'=>$u]); exit;
  }
  if ($path === 'uploads/avatar' && $method === 'POST') {
    $uid=0; $h=$_SERVER['HTTP_AUTHORIZATION']??'';
    if(preg_match('/Bearer\s+(.+)/i',$h,$mm)){ $st=$pdo->prepare('SELECT user_id FROM sessions WHERE token=? AND expires_at>CURRENT_TIMESTAMP');$st->execute([trim($mm[1])]);$uid=(int)$st->fetchColumn(); }
    if($uid<=0){http_response_code(401);echo json_encode(['ok'=>false,'message'=>'Oturum gerekli.']);exit;}
    ben_enforce_rate_limit($pdo, 'avatar-upload-user:'.$uid, 12, 3600);
    if(!isset($_FILES['avatar'])||$_FILES['avatar']['error']!==UPLOAD_ERR_OK){http_response_code(422);echo json_encode(['ok'=>false,'message'=>'Profil fotoğrafı alınamadı.']);exit;}
    $tmp=$_FILES['avatar']['tmp_name'];
    $size=(int)($_FILES['avatar']['size']??0);
    if(!is_uploaded_file($tmp)||$size<=0||$size>8*1024*1024){http_response_code(413);echo json_encode(['ok'=>false,'message'=>'Profil fotoğrafı en fazla 8 MB olabilir.']);exit;}
    $info=@getimagesize($tmp);
    $mime=strtolower((string)($info['mime']??''));
    $extensions=['image/jpeg'=>'jpg','image/png'=>'png','image/webp'=>'webp'];
    if(!$info||!isset($extensions[$mime])){http_response_code(415);echo json_encode(['ok'=>false,'message'=>'Desteklenmeyen profil fotoğrafı.']);exit;}
    $dir=__DIR__.'/uploads/avatars';
    if(!is_dir($dir)&&!mkdir($dir,0775,true)&&!is_dir($dir)){http_response_code(500);echo json_encode(['ok'=>false,'message'=>'Yükleme klasörü oluşturulamadı.']);exit;}
    $name='u_'.$uid.'_'.bin2hex(random_bytes(8)).'.'.$extensions[$mime];
    $target=$dir.'/'.$name;
    if(!move_uploaded_file($tmp,$target)){http_response_code(500);echo json_encode(['ok'=>false,'message'=>'Profil fotoğrafı kaydedilemedi.']);exit;}
    $scheme=(!empty($_SERVER['HTTPS'])&&$_SERVER['HTTPS']!=='off')?'https':'http';$url=$scheme.'://'.($_SERVER['HTTP_HOST']??'localhost').'/uploads/avatars/'.rawurlencode($name);echo json_encode(['ok'=>true,'url'=>$url]);exit;
  }
  if ($path === 'uploads/media' && $method === 'POST') {
    $uid=0;$h=$_SERVER['HTTP_AUTHORIZATION']??'';if(preg_match('/Bearer\s+(.+)/i',$h,$mm)){ $st=$pdo->prepare('SELECT user_id FROM sessions WHERE token=? AND expires_at>CURRENT_TIMESTAMP');$st->execute([trim($mm[1])]);$uid=(int)$st->fetchColumn(); }
    if($uid<=0){http_response_code(401);echo json_encode(['ok'=>false,'message'=>'Oturum gerekli.']);exit;}
    ben_enforce_rate_limit($pdo, 'media-upload-user:'.$uid, 20, 3600);
    if(!isset($_FILES['media'])||$_FILES['media']['error']!==UPLOAD_ERR_OK){http_response_code(422);echo json_encode(['ok'=>false,'message'=>'Medya alınamadı.']);exit;}
    $tmp=$_FILES['media']['tmp_name'];
    $size=(int)($_FILES['media']['size']??0);
    if(!is_uploaded_file($tmp)||$size<=0||$size>100*1024*1024){http_response_code(413);echo json_encode(['ok'=>false,'message'=>'Medya dosyası en fazla 100 MB olabilir.']);exit;}
    $mime=ben_detect_mime($tmp);
    $allowed=['image/jpeg'=>'jpg','image/png'=>'png','image/webp'=>'webp','video/mp4'=>'mp4','video/quicktime'=>'mov','video/webm'=>'webm'];
    if(!isset($allowed[$mime])){http_response_code(415);echo json_encode(['ok'=>false,'message'=>'Desteklenmeyen medya türü.']);exit;}
    if(str_starts_with($mime,'image/')&&$size>15*1024*1024){http_response_code(413);echo json_encode(['ok'=>false,'message'=>'Fotoğraf dosyası en fazla 15 MB olabilir.']);exit;}
    $dir=dirname(__DIR__).'/storage/media';
    if(!is_dir($dir)&&!mkdir($dir,0775,true)&&!is_dir($dir)){http_response_code(500);echo json_encode(['ok'=>false,'message'=>'Güvenli medya klasörü oluşturulamadı.']);exit;}
    $name='u_'.$uid.'_'.bin2hex(random_bytes(10)).'.'.$allowed[$mime];
    $target=$dir.'/'.$name;
    if(!move_uploaded_file($tmp,$target)){http_response_code(500);echo json_encode(['ok'=>false,'message'=>'Medya kaydedilemedi.']);exit;}
    $requestPath=parse_url($_SERVER['REQUEST_URI']??'/api/uploads/media',PHP_URL_PATH)?:'/api/uploads/media';
    $apiPrefix=preg_replace('#/uploads/media/?$#','',$requestPath)?:'/api';
    // Return a relative path so clients resolve it against their configured API
    // origin; never trust the inbound Host header for an authenticated media URL.
    $url=rtrim($apiPrefix,'/').'/media/'.rawurlencode($name);
    echo json_encode(['ok'=>true,'url'=>$url]);exit;
  }
  if ($path === 'auth/logout' && $method === 'POST') { $h=$_SERVER['HTTP_AUTHORIZATION']??''; if (preg_match('/Bearer\s+(.+)/i',$h,$mm)) { $pdo->prepare('DELETE FROM sessions WHERE token=?')->execute([trim($mm[1])]); } echo json_encode(['ok'=>true]); exit; }
  if ($path === 'users/profile' && $method === 'POST') {
    $uid=ben_require_user_id($pdo); $username=trim((string)($input['username']??'')); $bio=trim((string)($input['bio']??'')); $avatar=trim((string)($input['avatar_url']??'')); $bioFont=trim((string)($input['bio_font']??'default')); $bioColor=(int)($input['bio_color']??12307199);
    if ($uid<=0 || strlen($username)<3) { http_response_code(422); echo json_encode(['ok'=>false,'message'=>'Geçerli kullanıcı adı gerekli.']); exit; }
    try { $st=$pdo->prepare('UPDATE users SET username=?, bio=?, avatar_url=?, bio_font=?, bio_color=? WHERE id=?'); $st->execute([$username,$bio,$avatar,$bioFont,$bioColor,$uid]); } catch (Throwable $e) { http_response_code(409); echo json_encode(['ok'=>false,'message'=>'Kullanıcı adı kullanılıyor.']); exit; }
    $st=$pdo->prepare('SELECT id,username,email,xp,coins,bio,avatar_url,bio_font,bio_color,created_at FROM users WHERE id=?'); $st->execute([$uid]); echo json_encode(['ok'=>true,'user'=>$st->fetch()]); exit;
  }
  if ($path === 'users/followers' && $method === 'GET') { $uid=(int)($_GET['user_id']??0); $st=$pdo->prepare('SELECT u.id,u.username,u.bio,u.avatar_url FROM users u JOIN follows f ON f.follower_id=u.id WHERE f.following_id=? ORDER BY f.created_at DESC'); $st->execute([$uid]); echo json_encode($st->fetchAll()); exit; }
  if ($path === 'users/following' && $method === 'GET') { $uid=(int)($_GET['user_id']??0); $st=$pdo->prepare('SELECT u.id,u.username,u.bio,u.avatar_url FROM users u JOIN follows f ON f.following_id=u.id WHERE f.follower_id=? ORDER BY f.created_at DESC'); $st->execute([$uid]); echo json_encode($st->fetchAll()); exit; }
  if ($path === 'auth/register' && $method === 'POST') {
    $username = trim((string)($input['username'] ?? ''));
    $email = strtolower(trim((string)($input['email'] ?? '')));
    $password = (string)($input['password'] ?? '');
    $ipHash = hash('sha256', (string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    ben_enforce_rate_limit($pdo, 'register-ip:'.$ipHash, 10, 3600);
    if ($email !== '') {
      ben_enforce_rate_limit($pdo, 'register-email:'.hash('sha256', $email), 3, 86400);
    }
    if (strlen($username) < 3) { http_response_code(422); echo json_encode(['ok'=>false,'message'=>'Kullanıcı adı en az 3 karakter olmalı.']); exit; }
    if (!filter_var($email, FILTER_VALIDATE_EMAIL)) { http_response_code(422); echo json_encode(['ok'=>false,'message'=>'Geçerli bir e-posta gir.']); exit; }
    if (strlen($password) < 6) { http_response_code(422); echo json_encode(['ok'=>false,'message'=>'Şifre en az 6 karakter olmalı.']); exit; }
    $check=$pdo->prepare('SELECT id FROM users WHERE email=? OR username=?'); $check->execute([$email,$username]);
    if ($check->fetchColumn()) { http_response_code(409); echo json_encode(['ok'=>false,'message'=>'E-posta veya kullanıcı adı zaten kayıtlı.']); exit; }
    $s=$pdo->prepare('INSERT INTO users(username,email,password_hash) VALUES(?,?,?)'); $s->execute([$username,$email,password_hash($password,PASSWORD_DEFAULT)]);
    $id=(int)$pdo->lastInsertId();
    $token=bin2hex(random_bytes(32)); $pdo->prepare("INSERT INTO sessions(token,user_id,expires_at) VALUES(?,?,datetime('now','+30 days'))")->execute([$token,$id]); echo json_encode(['ok'=>true,'token'=>$token,'user'=>['id'=>$id,'username'=>$username,'email'=>$email,'xp'=>0,'coins'=>0,'bio'=>'','avatar_url'=>'','bio_font'=>'default','bio_color'=>12307199]]); exit;
  }
  if ($path === 'auth/login' && $method === 'POST') {
    $email = strtolower(trim((string)($input['email'] ?? ''))); $password=(string)($input['password'] ?? '');
    $ipHash = hash('sha256', (string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    ben_enforce_rate_limit($pdo, 'login-ip:'.$ipHash, 80, 3600);
    ben_enforce_rate_limit($pdo, 'login-email:'.hash('sha256', $email), 10, 900);
    $s=$pdo->prepare('SELECT id,username,email,password_hash,xp,coins,bio,avatar_url,bio_font,bio_color FROM users WHERE email=?'); $s->execute([$email]); $u=$s->fetch();
    if (!$u || !password_verify($password,$u['password_hash'])) { http_response_code(401); echo json_encode(['ok'=>false,'message'=>'E-posta veya şifre hatalı.']); exit; }
    unset($u['password_hash']);
    $token=bin2hex(random_bytes(32)); $pdo->prepare("INSERT INTO sessions(token,user_id,expires_at) VALUES(?,?,datetime('now','+30 days'))")->execute([$token,(int)$u['id']]); echo json_encode(['ok'=>true,'token'=>$token,'user'=>$u]); exit;
  }
  if ($path === 'users' && $method === 'GET') {
    $q=trim((string)($_GET['q']??''));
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

  if ($path === 'memories' && $method === 'GET') {
    $uid=ben_optional_user_id($pdo);
    $scope=trim((string)($_GET['scope']??'discover'));
    $limit=max(1,min(100,(int)($_GET['limit']??50)));
    $beforeId=max(0,(int)($_GET['before_id']??0));
    $where="(m.expires_at IS NULL OR m.expires_at > CURRENT_TIMESTAMP)";
    if($beforeId>0){$where.=" AND m.id < $beforeId";}
    $where .= " AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$uid AND b.blocked_id=m.user_id) OR (b.blocker_id=m.user_id AND b.blocked_id=$uid))";
    if($scope==='following') {
      // The following feed may show public and follower-only posts from followed
      // accounts, but must never expose their private memories.
      $where.=" AND (m.user_id=$uid OR (m.privacy IN ('public','followers') AND EXISTS (SELECT 1 FROM follows f WHERE f.follower_id=$uid AND f.following_id=m.user_id)))";
    } else {
      $where.=" AND (m.privacy='public' OR m.user_id=$uid OR (m.privacy='followers' AND EXISTS (SELECT 1 FROM follows f WHERE f.follower_id=$uid AND f.following_id=m.user_id)))";
    }
    $requestedUserId=(int)($_GET['user_id']??0);
    if($requestedUserId>0){$where.=" AND m.user_id=$requestedUserId";}
    $searchQuery=trim((string)($_GET['q']??''));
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
    $mediaUrl=trim((string)($input['media_url']??''));
    $rawTags=$input['tags']??[];
    if(!is_array($rawTags)||count($rawTags)>12){ben_error('Bir anıya en fazla 12 etiket ekleyebilirsin.',422,'INVALID_MEMORY_TAGS');}
    $tags=[];$seenTags=[];
    foreach($rawTags as $rawTag){
      if(!is_string($rawTag)){ben_error('Etiket biçimi geçersiz.',422,'INVALID_MEMORY_TAGS');}
      $tag=trim(preg_replace('/^#+/u','',$rawTag)??'');
      if($tag==='')continue;
      if(!preg_match('/^[\p{L}\p{N}_-]{1,32}$/u',$tag)){ben_error('Etiketler 1-32 karakter olmalı.',422,'INVALID_MEMORY_TAGS');}
      $normalized=function_exists('mb_strtolower')?mb_strtolower($tag,'UTF-8'):strtolower($tag);
      if(isset($seenTags[$normalized]))continue;
      $seenTags[$normalized]=true;$tags[]=$normalized;
    }
    $lat=$input['lat']??null;
    $lng=$input['lng']??null;
    if($title===''||strlen($title)>160||strlen($body)>10000){ben_error('Anı başlığı veya metni geçersiz.',422,'INVALID_MEMORY');}
    if(!in_array($type,['photo','text','video','music','location'],true)){ben_error('Anı türü geçersiz.',422,'INVALID_MEMORY_TYPE');}
    if(!in_array($privacy,['public','followers','private'],true)){ben_error('Gizlilik seçimi geçersiz.',422,'INVALID_PRIVACY');}
    if(!in_array($postType,['memory','story'],true)){ben_error('Paylaşım türü geçersiz.',422,'INVALID_POST_TYPE');}
    if(($lat===null)!==($lng===null) || ($lat!==null && (!is_numeric($lat)||!is_numeric($lng)||!is_finite((float)$lat)||!is_finite((float)$lng)||abs((float)$lat)>90||abs((float)$lng)>180))){
      ben_error('Anı konumu geçersiz.',422,'INVALID_COORDINATES');
    }
    if($mediaUrl!==''){
      $mediaPath=parse_url($mediaUrl,PHP_URL_PATH);
      if(!is_string($mediaPath)||!preg_match('#/api/media/[A-Za-z0-9._-]{1,200}$#',$mediaPath)){
        ben_error('Medya adresi BEN güvenli medya yoluna ait değil.',422,'INVALID_MEDIA_URL');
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

    $sql = 'INSERT INTO memories(user_id,client_id,title,body,lat,lng,location_accuracy,media_type,privacy,post_type,expires_at,media_url,tags) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)';
    try {
      $s = $pdo->prepare($sql);
      $s->execute([
        $uid,
        $clientId !== '' ? $clientId : null,
        $title,
        $body,
        $lat,
        $lng,
        $input['location_accuracy'] ?? null,
        $type,
        $privacy,
        $postType,
        $expiresAt,
        $mediaUrl,
        json_encode($tags, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES),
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

    echo json_encode(['ok' => true, 'id' => $pdo->lastInsertId(), 'deduplicated' => false]);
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
      $pdo->prepare('DELETE FROM notifications WHERE target_type=\'memory\' AND target_id=?')->execute([$memoryId]);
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
    echo json_encode(['ok'=>true,'active'=>$active,'count'=>(int)$count->fetchColumn()]); exit;
  }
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
      // Remove notifications for the parent and its replies before deleting
      // the comment rows that identify child targets.
      $pdo->prepare('DELETE FROM notifications WHERE target_comment_id IN (SELECT id FROM comments WHERE parent_comment_id=?) OR target_comment_id=?')->execute([$commentId, $commentId]);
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
  if ($path === 'messages/conversations' && $method === 'GET') {
    $uid=ben_require_user_id($pdo);
    $sql="SELECT u.id,u.username,u.avatar_url,m.body AS preview,m.created_at,m.sender_id,m.is_read FROM users u JOIN (SELECT CASE WHEN sender_id=$uid THEN receiver_id ELSE sender_id END AS other_id,MAX(id) AS last_id FROM messages WHERE sender_id=$uid OR receiver_id=$uid GROUP BY other_id) x ON x.other_id=u.id JOIN messages m ON m.id=x.last_id AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$uid AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$uid)) ORDER BY m.id DESC";
    echo json_encode($pdo->query($sql)->fetchAll());exit;
  }
  if ($path === 'messages' && $method === 'GET') { $uid=ben_require_user_id($pdo);$other=(int)($_GET['with_user_id']??0);if($other>0){$blocked=$pdo->prepare('SELECT 1 FROM user_blocks WHERE (blocker_id=? AND blocked_id=?) OR (blocker_id=? AND blocked_id=?)');$blocked->execute([$uid,$other,$other,$uid]);if($blocked->fetchColumn()){ben_error('Bu kullanıcıyla mesajlaşma engellendi.',403,'USER_BLOCKED');}$s=$pdo->prepare('SELECT * FROM messages WHERE (sender_id=? AND receiver_id=?) OR (sender_id=? AND receiver_id=?) ORDER BY id');$s->execute([$uid,$other,$other,$uid]);}else{$s=$pdo->prepare('SELECT * FROM messages WHERE sender_id=? OR receiver_id=? ORDER BY id');$s->execute([$uid,$uid]);}echo json_encode($s->fetchAll());exit; }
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
    $other=(int)($_POST['with_user_id']??$input['with_user_id']??0);
    if($other>0){$s=$pdo->prepare('UPDATE messages SET is_read=1 WHERE receiver_id=? AND sender_id=?');$s->execute([$uid,$other]);}
    else{$s=$pdo->prepare('UPDATE messages SET is_read=1 WHERE receiver_id=?');$s->execute([$uid]);}
    ben_ok();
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
    $afterId = max(0, (int)($_GET['after_id'] ?? 0));
    $limit = max(1, min(100, (int)($_GET['limit'] ?? 30)));
    ben_json(ben_notification_feed($pdo, $uid, $afterId, $limit));
  }
  if (preg_match('#^notifications/(\\d+)$#', $path, $m) && $method === 'DELETE') {
    $uid = ben_require_user_id($pdo);
    $statement = $pdo->prepare('DELETE FROM notifications WHERE id=? AND user_id=?');
    $statement->execute([(int)$m[1], $uid]);
    ben_ok(['deleted' => $statement->rowCount() > 0]);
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
  if ($path === 'notifications' && $method === 'GET') { $uid=ben_require_user_id($pdo); ben_prune_notifications($pdo,$uid); $s=$pdo->prepare('SELECT id,type,text,is_read,created_at,target_type,target_id,actor_user_id,target_comment_id FROM notifications WHERE user_id=? ORDER BY id DESC LIMIT 100'); $s->execute([$uid]); echo json_encode($s->fetchAll()); exit; }
  if ($path === 'regions/resolve' && $method === 'GET') {
    $lat=(float)($_GET['lat']??0); $lng=(float)($_GET['lng']??0);
    if(abs($lat)>90||abs($lng)>180){http_response_code(422);echo json_encode(['ok'=>false,'message'=>'Geçersiz konum.']);exit;}
    $region=''; $country='TR';
    $url='https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat='.rawurlencode((string)$lat).'&lon='.rawurlencode((string)$lng).'&zoom=10&addressdetails=1';
    $ctx=stream_context_create(['http'=>['timeout'=>3,'header'=>"User-Agent: BENApp/1.0\r\nAccept: application/json\r\n"]]);
    $raw=@file_get_contents($url,false,$ctx); $geo=$raw?json_decode($raw,true):null;
    if(is_array($geo)&&isset($geo['address'])){ $a=$geo['address']; $region=(string)($a['city']??$a['town']??$a['municipality']??$a['county']??$a['state']??''); $country=(string)($a['country_code']??'tr'); }
    echo json_encode(['ok'=>true,'region'=>$region?:'Bölgesel BEN','country'=>strtoupper($country),'lat'=>$lat,'lng'=>$lng]);exit;
  }
  if ($path === 'regional/rooms' && $method === 'GET') {
    $lat=(float)($_GET['lat']??0); $lng=(float)($_GET['lng']??0);
    $url='https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat='.rawurlencode((string)$lat).'&lon='.rawurlencode((string)$lng).'&zoom=10&addressdetails=1';
    $ctx=stream_context_create(['http'=>['timeout'=>3,'header'=>"User-Agent: BENApp/1.0\r\nAccept: application/json\r\n"]]); $raw=@file_get_contents($url,false,$ctx); $geo=$raw?json_decode($raw,true):null; $a=is_array($geo)?($geo['address']??[]):[];
    $region=(string)($a['city']??$a['town']??$a['municipality']??$a['county']??$a['state']??'Bölgesel BEN'); $country=strtoupper((string)($a['country_code']??'tr')); $slug=strtolower(preg_replace('/[^a-z0-9]+/i','-',iconv('UTF-8','ASCII//TRANSLIT',$country.'-'.$region))); if($slug==='')$slug='tr-regional';
    $q=$pdo->prepare('INSERT OR IGNORE INTO regional_rooms(slug,name,country) VALUES(?,?,?)');$q->execute([$slug,$region,$country]);$q=$pdo->prepare('SELECT id,slug,name,country FROM regional_rooms WHERE slug=?');$q->execute([$slug]);$room=$q->fetch(); echo json_encode(['ok'=>true,'room_id'=>$room['id']??null,'region'=>$region,'country'=>$country,'room'=>$room]);exit;
  }
  if ($path === 'regional/messages' && $method === 'GET') { $viewer=ben_require_user_id($pdo); $rid=(int)($_GET['room_id']??0); $q=$pdo->prepare('SELECT rm.*,u.username,u.avatar_url FROM regional_messages rm LEFT JOIN users u ON u.id=rm.user_id WHERE rm.room_id=? AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=? AND b.blocked_id=rm.user_id) OR (b.blocker_id=rm.user_id AND b.blocked_id=?)) ORDER BY rm.id DESC LIMIT 100');$q->execute([$rid,$viewer,$viewer]);echo json_encode(array_reverse($q->fetchAll()));exit; }
  if ($path === 'regional/messages' && $method === 'POST') { $rid=(int)($input['room_id']??0);$uid=ben_require_user_id($pdo);$body=trim((string)($input['body']??''));if($rid<=0||$uid<=0||$body===''){http_response_code(422);echo json_encode(['ok'=>false,'message'=>'Geçerli oda ve mesaj gerekli.']);exit;}$q=$pdo->prepare('INSERT INTO regional_messages(room_id,user_id,body) VALUES(?,?,?)');$q->execute([$rid,$uid,$body]);echo json_encode(['ok'=>true,'id'=>$pdo->lastInsertId()]);exit; }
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
  if ($path === 'live/ice-servers' && $method === 'GET') {
    $uid=ben_require_user_id($pdo);
    $stunUrls=['stun:stun.l.google.com:19302','stun:stun.cloudflare.com:3478'];
    $servers=[['urls'=>$stunUrls]];
    $turnUrls=array_values(array_filter(array_map('trim',explode(',',(string)ben_env('BEN_TURN_URLS','')))));
    $turnSecret=ben_env('BEN_TURN_SHARED_SECRET');
    if(count($turnUrls)>0 && is_string($turnSecret) && trim($turnSecret)!==''){
      // Coturn REST API credentials are signed on the server and expire quickly.
      // Never ship the shared secret inside the mobile application.
      $expiresAt=time()+3600;
      $username=$expiresAt.':'.$uid;
      $credential=base64_encode(hash_hmac('sha1',$username,$turnSecret,true));
      $servers[]=['urls'=>$turnUrls,'username'=>$username,'credential'=>$credential];
    }
    ben_json(['ok'=>true,'ice_servers'=>$servers,'turn_available'=>count($servers)>1]);
  }

  if (preg_match('#^live/(\\d+)/chat$#', $path, $m) && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    $liveId = (int)$m[1];
    $room = $pdo->prepare("SELECT user_id FROM lives WHERE id=? AND status='live'");
    $room->execute([$liveId]);
    $hostUserId = (int)$room->fetchColumn();
    if ($hostUserId <= 0) ben_error('Canlı yayın sona ermiş.', 404, 'LIVE_ENDED');

    $peer = $pdo->prepare(
      "SELECT 1 FROM live_peers WHERE live_id=? AND user_id=?
       AND last_seen_at > datetime('now','-90 seconds') LIMIT 1"
    );
    $peer->execute([$liveId, $uid]);
    if (!$peer->fetchColumn()) ben_error('Sohbeti görmek için canlı yayına katılmalısın.', 403, 'LIVE_JOIN_REQUIRED');

    $messages = $pdo->prepare(
      "SELECT c.id,c.body,c.created_at,c.user_id,u.username,u.avatar_url
       FROM live_chat_messages c JOIN users u ON u.id=c.user_id
       WHERE c.live_id=?
         AND NOT EXISTS (SELECT 1 FROM user_blocks b
           WHERE (b.blocker_id=? AND b.blocked_id=c.user_id)
              OR (b.blocker_id=c.user_id AND b.blocked_id=?))
       ORDER BY c.id DESC LIMIT 40"
    );
    $messages->execute([$liveId, $uid, $uid]);
    $messageRows = array_reverse($messages->fetchAll(PDO::FETCH_ASSOC));

    $gifts = $pdo->prepare(
      "SELECT g.id,g.gift_key,g.amount,g.created_at,g.sender_id,u.username
       FROM live_gifts g JOIN users u ON u.id=g.sender_id
       WHERE g.live_id=?
         AND NOT EXISTS (SELECT 1 FROM user_blocks b
           WHERE (b.blocker_id=? AND b.blocked_id=g.sender_id)
              OR (b.blocker_id=g.sender_id AND b.blocked_id=?))
       ORDER BY g.id DESC LIMIT 12"
    );
    $gifts->execute([$liveId, $uid, $uid]);
    ben_json([
      'messages' => $messageRows,
      'gifts' => array_reverse($gifts->fetchAll(PDO::FETCH_ASSOC)),
      'host_user_id' => $hostUserId,
    ]);
  }

  if (preg_match('#^live/(\\d+)/chat$#', $path, $m) && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    $liveId = (int)$m[1];
    ben_enforce_rate_limit($pdo, 'live-chat-user:'.$uid, 180, 3600);
    $body = trim((string)($input['body'] ?? ''));
    if ($body === '' || strlen($body) > 300 || preg_match('/[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F]/', $body)) {
      ben_error('Canlı yorumu 1-300 karakter olmalı.', 422, 'INVALID_LIVE_COMMENT');
    }
    $active = $pdo->prepare(
      "SELECT 1 FROM live_peers p JOIN lives l ON l.id=p.live_id
       WHERE p.live_id=? AND p.user_id=? AND l.status='live'
         AND p.last_seen_at > datetime('now','-90 seconds') LIMIT 1"
    );
    $active->execute([$liveId, $uid]);
    if (!$active->fetchColumn()) ben_error('Yorum yapmak için canlı yayına katılmalısın.', 403, 'LIVE_JOIN_REQUIRED');

    $insert = $pdo->prepare('INSERT INTO live_chat_messages(live_id,user_id,body) VALUES(?,?,?)');
    $insert->execute([$liveId, $uid, $body]);
    $messageId = (int)$pdo->lastInsertId();
    $row = $pdo->prepare(
      'SELECT c.id,c.body,c.created_at,c.user_id,u.username,u.avatar_url
       FROM live_chat_messages c JOIN users u ON u.id=c.user_id WHERE c.id=?'
    );
    $row->execute([$messageId]);
    ben_json(['ok'=>true,'message'=>$row->fetch(PDO::FETCH_ASSOC)]);
  }

  if (preg_match('#^live/(\\d+)/gift$#', $path, $m) && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'live-gift-user:'.$uid, 30, 3600);
    try {
      $result = ben_send_live_gift($pdo, $uid, (int)$m[1], trim((string)($input['gift_key'] ?? '')));
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error($error->getMessage(), $status >= 400 && $status <= 599 ? $status : 422, 'LIVE_GIFT_FAILED');
    }
    ben_json(['ok'=>true] + $result);
  }

  if ($path === 'live' && $method === 'GET') {
    ben_prune_stale_live_sessions($pdo);
    $sql = "SELECT l.*,u.username,u.avatar_url,(SELECT COUNT(*) FROM live_peers lp WHERE lp.live_id=l.id AND lp.role='viewer' AND lp.last_seen_at > datetime('now','-30 seconds')) viewers FROM lives l LEFT JOIN users u ON u.id=l.user_id WHERE l.status='live' ORDER BY l.id DESC";
    echo json_encode($pdo->query($sql)->fetchAll()); exit;
  }
  if ($path === 'live' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'live-start-user:'.$uid, 6, 3600);
    if ($uid <= 0) { http_response_code(401); echo json_encode(['ok'=>false,'message'=>'CANLI başlatmak için giriş yapmalısın.']); exit; }
    $check=$pdo->prepare('SELECT 1 FROM users WHERE id=?'); $check->execute([$uid]);
    if (!$check->fetchColumn()) { http_response_code(401); echo json_encode(['ok'=>false,'message'=>'Kullanıcı bulunamadı.']); exit; }
    $hostPeer=trim((string)($input['host_peer_id']??''));
    if ($hostPeer==='' || strlen($hostPeer)>100) { http_response_code(422); echo json_encode(['ok'=>false,'message'=>'Canlı yayın oturumu oluşturulamadı.']); exit; }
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
  if (preg_match('#^live/(\d+)/signals$#',$path,$m) && $method==='GET') {
    $uid=ben_require_user_id($pdo); $liveId=(int)$m[1]; $peerId=trim((string)($_GET['peer_id']??''));
    ben_enforce_rate_limit($pdo, 'live-poll-user:'.$uid, 6000, 3600);
    if (!ben_live_has_active_host($pdo, $liveId)) {
      ben_prune_stale_live_sessions($pdo);
      ben_error('Canlı yayın sona erdi veya yayıncı bağlantısı kesildi.', 404, 'LIVE_ENDED');
    }
    if($peerId===''){http_response_code(422);echo json_encode(['ok'=>false,'message'=>'Peer gerekli.']);exit;}
    $check=$pdo->prepare('SELECT 1 FROM live_peers WHERE peer_id=? AND live_id=? AND user_id=?');$check->execute([$peerId,$liveId,$uid]);if(!$check->fetchColumn()){http_response_code(403);echo json_encode(['ok'=>false,'message'=>'Peer doğrulanamadı.']);exit;}
    $q=$pdo->prepare('SELECT s.id,s.from_peer,s.to_peer,s.kind,s.payload,s.created_at FROM live_signals s JOIN live_peers sender ON sender.peer_id=s.from_peer AND sender.live_id=s.live_id WHERE s.live_id=? AND s.to_peer=? AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=? AND b.blocked_id=sender.user_id) OR (b.blocker_id=sender.user_id AND b.blocked_id=?)) ORDER BY s.id LIMIT 100');$q->execute([$liveId,$peerId,$uid,$uid]);$signals=$q->fetchAll();
    if($signals){$ids=array_column($signals,'id');$placeholders=implode(',',array_fill(0,count($ids),'?'));$pdo->prepare("DELETE FROM live_signals WHERE id IN ($placeholders)")->execute($ids);}
    foreach($signals as &$signal){$signal['payload']=json_decode((string)$signal['payload'],true)??[];} unset($signal);
    echo json_encode(['ok'=>true,'signals'=>$signals]); exit;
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
  if ($path === 'coins/gift' && $method === 'POST') {
    $from = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'coin-gift-user:'.$from, 60, 3600);
    $to = (int)($input['to_user'] ?? 0);
    $amount = (int)($input['amount'] ?? 0);
    try {
      ben_send_coin_gift($pdo, $from, $to, $amount);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 422,
        $status === 404 ? 'USER_NOT_FOUND' : 'INVALID_GIFT'
      );
    }
    ben_ok();
  }
  http_response_code(404); echo json_encode(['ok'=>false,'message'=>'Endpoint bulunamadı']);
} catch (Throwable $e) {
  error_log(sprintf(
    '[BEN API %s] %s %s: %s at %s:%d',
    $requestId,
    $method,
    $path,
    get_class($e) . ': ' . $e->getMessage(),
    $e->getFile(),
    $e->getLine()
  ));
  if (ben_env('BEN_DEBUG','0') === '1') ben_error($e->getMessage(),500,'INTERNAL_ERROR');
  ben_error('Beklenmeyen bir sunucu hatası oluştu. Referans: ' . $requestId,500,'INTERNAL_ERROR');
}
