<?php
declare(strict_types=1);

/**
 * Dispatch BEN Trust HTTP routes.
 *
 * Existing public URLs, authorization checks, rate limits and response
 * envelopes are retained. Unmatched paths fall through to the next module.
 */
function ben_dispatch_trust_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input,
  array $query
): void {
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

if ($path === 'admin/reports' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    if (!ben_is_admin_user($uid)) ben_error('Yönetici yetkisi gerekli.', 403, 'ADMIN_REQUIRED');
    $status = trim((string)($query['status'] ?? 'open'));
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
}
