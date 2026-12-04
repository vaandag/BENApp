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
require __DIR__ . '/lib/live_chat.php';
require __DIR__ . '/lib/notifications.php';
require __DIR__ . '/lib/notification_engine.php';
require __DIR__ . '/lib/coins.php';
require __DIR__ . '/lib/memories.php';
require __DIR__ . '/lib/world.php';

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
  ben_dispatch_identity_routes($pdo, $path, $method, $input);
  ben_dispatch_memory_routes($pdo, $path, $method, $input, $_GET, $privateMediaDir);
  ben_dispatch_trust_routes($pdo, $path, $method, $input, $_GET);
  ben_dispatch_social_routes($pdo, $path, $method, $input, $_GET);
  ben_dispatch_social_comment_routes($pdo, $path, $method, $input);
  ben_dispatch_social_progress_routes($pdo, $path, $method);
  ben_dispatch_connect_routes($pdo, $path, $method, $input, $_GET, $_POST);
  ben_dispatch_connect_live_routes($pdo, $path, $method, $input, $_GET);
  ben_dispatch_connect_aux_routes($pdo, $path, $method, $input, $_GET);
  ben_dispatch_economy_routes($pdo, $path, $method, $input, $_GET);
  ben_dispatch_media_upload_routes($pdo, $path, $method, $input);
  ben_dispatch_world_routes($pdo, $path, $method, $_GET);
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
