<?php
declare(strict_types=1);

require_once __DIR__ . '/password_change.php';
require_once __DIR__ . '/password_recovery.php';
require_once __DIR__ . '/account_deletion_requests.php';

/**
 * Dispatch BEN Identity and session endpoints.
 * Public paths, password checks, rate limits, session lifetimes and response
 * shapes remain compatible with existing application versions.
 */
function ben_dispatch_identity_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input
): void {
if ($path === 'account/deletion/request' && $method === 'POST') {
    $email = strtolower(trim((string)($input['email'] ?? '')));
    $ipHash = hash('sha256', (string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    ben_enforce_rate_limit($pdo, 'account-deletion-request-ip:' . $ipHash, 5, 3600);
    if (filter_var($email, FILTER_VALIDATE_EMAIL)) {
      ben_enforce_rate_limit(
        $pdo,
        'account-deletion-request-email:' . hash('sha256', $email),
        3,
        3600
      );
    }
    try {
      $result = ben_request_external_account_deletion($pdo, $email);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 503,
        $status === 422 ? 'INVALID_EMAIL' : 'ACCOUNT_DELETION_UNAVAILABLE'
      );
    }
    ben_ok($result);
  }

if ($path === 'account/deletion/confirm' && $method === 'POST') {
    $email = strtolower(trim((string)($input['email'] ?? '')));
    $ipHash = hash('sha256', (string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    ben_enforce_rate_limit($pdo, 'account-deletion-confirm-ip:' . $ipHash, 12, 3600);
    if (filter_var($email, FILTER_VALIDATE_EMAIL)) {
      ben_enforce_rate_limit(
        $pdo,
        'account-deletion-confirm-email:' . hash('sha256', $email),
        8,
        900
      );
    }
    try {
      $result = ben_complete_external_account_deletion(
        $pdo,
        $email,
        (string)($input['code'] ?? ''),
        dirname(__DIR__, 2) . '/public/uploads/avatars',
        dirname(__DIR__, 2) . '/storage/media'
      );
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 422,
        'INVALID_ACCOUNT_DELETION_CODE'
      );
    }
    ben_ok($result);
  }

if ($path === 'auth/password/recovery/request' && $method === 'POST') {
    $email = strtolower(trim((string)($input['email'] ?? '')));
    $ipHash = hash('sha256', (string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    ben_enforce_rate_limit($pdo, 'password-recovery-ip:' . $ipHash, 10, 3600);
    if (filter_var($email, FILTER_VALIDATE_EMAIL)) {
      ben_enforce_rate_limit(
        $pdo,
        'password-recovery-email:' . hash('sha256', $email),
        3,
        900
      );
    }
    try {
      $result = ben_request_password_recovery($pdo, $email);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 503,
        $status === 422 ? 'INVALID_EMAIL' : 'PASSWORD_RECOVERY_UNAVAILABLE'
      );
    }
    ben_ok($result);
  }

if ($path === 'auth/password/recovery/complete' && $method === 'POST') {
    $email = strtolower(trim((string)($input['email'] ?? '')));
    $ipHash = hash('sha256', (string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    ben_enforce_rate_limit($pdo, 'password-recovery-complete-ip:' . $ipHash, 12, 900);
    if (filter_var($email, FILTER_VALIDATE_EMAIL)) {
      ben_enforce_rate_limit(
        $pdo,
        'password-recovery-complete-email:' . hash('sha256', $email),
        8,
        900
      );
    }
    try {
      $result = ben_complete_password_recovery(
        $pdo,
        $email,
        (string)($input['code'] ?? ''),
        (string)($input['new_password'] ?? '')
      );
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 422,
        'INVALID_PASSWORD_RECOVERY'
      );
    }
    ben_ok($result);
  }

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
      dirname(__DIR__, 2) . '/public/uploads/avatars',
      dirname(__DIR__, 2) . '/storage/media'
    );
    ben_ok(['deleted'=>true]);
  }

if ($path === 'account/password' && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'account-password-user:' . $uid, 8, 3600);
    $sessionToken = ben_bearer_token();
    try {
      $result = ben_change_account_password(
        $pdo,
        $uid,
        (string)($input['current_password'] ?? ''),
        (string)($input['new_password'] ?? ''),
        $sessionToken ?? ''
      );
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $code = match ($status) {
        401 => 'AUTH_REQUIRED',
        403 => 'PASSWORD_CONFIRMATION_FAILED',
        404 => 'USER_NOT_FOUND',
        409 => 'PASSWORD_CHANGED_CONCURRENTLY',
        default => 'INVALID_PASSWORD',
      };
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 422,
        $code
      );
    }
    ben_ok($result);
  }

if ($path === 'auth/me' && $method === 'GET') {
    $h=$_SERVER['HTTP_AUTHORIZATION']??'';
    if (!preg_match('/Bearer\s+(.+)/i',$h,$mm)) { http_response_code(401); echo json_encode(['ok'=>false,'message'=>'Oturum gerekli.']); exit; }
    $st=$pdo->prepare('SELECT user_id FROM sessions WHERE token=? AND expires_at>CURRENT_TIMESTAMP'); $st->execute([trim($mm[1])]); $uid=(int)$st->fetchColumn();
    if (!$uid) { http_response_code(401); echo json_encode(['ok'=>false,'message'=>'Oturum süresi dolmuş.']); exit; }
    $st=$pdo->prepare('SELECT id,username,email,xp,coins,bio,avatar_url,bio_font,bio_color,created_at FROM users WHERE id=?'); $st->execute([$uid]); $u=$st->fetch(); echo json_encode(['ok'=>true,'user'=>$u]); exit;
  }

if ($path === 'auth/logout' && $method === 'POST') { $h=$_SERVER['HTTP_AUTHORIZATION']??''; if (preg_match('/Bearer\s+(.+)/i',$h,$mm)) { $pdo->prepare('DELETE FROM sessions WHERE token=?')->execute([trim($mm[1])]); } echo json_encode(['ok'=>true]); exit; }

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
}
