<?php
declare(strict_types=1);

require_once __DIR__ . '/region_service.php';

/**
 * Dispatch BEN World region resolution and regional-room lookup/creation.
 * Public query keys and response envelopes remain compatible.
 */
function ben_dispatch_world_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $query
): void {
  if (($path === 'regions/resolve' || $path === 'regional/rooms') && $method === 'GET') {
    $remoteAddress = trim((string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    $ipIdentity = hash('sha256', $remoteAddress !== '' ? $remoteAddress : 'unknown');
    ben_enforce_rate_limit($pdo, 'world-region-ip:' . $ipIdentity, 180, 60);
    $viewerId = ben_optional_user_id($pdo);
    if ($viewerId > 0) {
      ben_enforce_rate_limit($pdo, 'world-region-user:' . $viewerId, 120, 60);
    }

    try {
      [$lat, $lng] = ben_world_coordinates_from_query($query);
    } catch (DomainException $error) {
      http_response_code(422);
      echo json_encode(['ok' => false, 'message' => $error->getMessage()]);
      exit;
    }

    if ($path === 'regions/resolve') {
      $region = ben_world_resolve_region($pdo, $lat, $lng);
      echo json_encode([
        'ok' => true,
        'region' => $region['region'],
        'country' => $region['country'],
        'lat' => $lat,
        'lng' => $lng,
      ]);
      exit;
    }

    $room = ben_world_get_or_create_regional_room($pdo, $lat, $lng);
    echo json_encode([
      'ok' => true,
      'room_id' => $room['id'],
      'region' => $room['name'],
      'country' => $room['country'],
      'room' => $room,
    ]);
    exit;
  }
}
