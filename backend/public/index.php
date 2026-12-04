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

  $privateMediaDir = dirname(__DIR__) . '/storage/media';
  $legacyMediaDir = __DIR__ . '/uploads/media';
  ben_migrate_legacy_media_files($legacyMediaDir, $privateMediaDir);
  ben_migrate_legacy_memory_media_urls($pdo);
  ben_dispatch_media_stream($pdo, $path, $method, $privateMediaDir);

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
  ben_dispatch_connect_admin_routes($pdo, $path, $method, $input, $_GET);
  ben_dispatch_economy_routes($pdo, $path, $method, $input, $_GET);
  ben_dispatch_media_upload_routes($pdo, $path, $method, $input);
  ben_dispatch_world_routes($pdo, $path, $method, $_GET);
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
