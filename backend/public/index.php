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
require __DIR__ . '/../core/api_router.php';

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
  ben_dispatch_api_routes($pdo, $path, $method, $input, $_GET, $_POST, $privateMediaDir);
  error_log(sprintf(
    '[BEN API %s] ROUTE_NOT_FOUND %s /%s',
    $requestId,
    $method,
    $path
  ));
  if (ben_env('BEN_DEBUG', '0') === '1') {
    ben_error(sprintf('Endpoint bulunamadı: %s /%s', $method, $path), 404, 'ENDPOINT_NOT_FOUND');
  }
  ben_error('Endpoint bulunamadı', 404, 'ENDPOINT_NOT_FOUND');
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
