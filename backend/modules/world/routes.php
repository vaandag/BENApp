<?php
declare(strict_types=1);

require_once __DIR__ . '/region_service.php';
require_once __DIR__ . '/map_ads.php';
require_once __DIR__ . '/featured_places.php';
require_once __DIR__ . '/events.php';
require_once __DIR__ . '/growth.php';

/**
 * Dispatch BEN World region, place-search, event and sponsored map routes.
 */
function ben_dispatch_world_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $query,
  array $input = []
): void {
  ben_dispatch_world_growth_routes($pdo, $path, $method, $query, $input);
  ben_dispatch_world_event_routes($pdo, $path, $method, $input, $query);

  if ($path === 'map/ads' && $method === 'GET') {
    $viewerId = ben_optional_user_id($pdo);
    $remoteAddress = trim((string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    ben_enforce_rate_limit($pdo, 'world-map-ads-ip:' . hash('sha256', $remoteAddress), 180, 60);
    if ($viewerId > 0) ben_enforce_rate_limit($pdo, 'world-map-ads-user:' . $viewerId, 120, 60);
    try {
      ben_json(['ok'=>true,'items'=>ben_world_map_ads($pdo,$query)]);
    } catch (DomainException $error) {
      ben_error($error->getMessage(), (int)$error->getCode() ?: 422, 'INVALID_MAP_AD_QUERY');
    }
  }

  if (str_starts_with($path, 'admin/map-ads')) {
    $adminId = ben_require_user_id($pdo);
    if (!ben_is_admin_user($adminId)) ben_error('Yönetici yetkisi gerekli.',403,'ADMIN_REQUIRED');
    ben_enforce_rate_limit($pdo, 'admin-map-ads:' . $adminId, 120, 3600);

    if ($path === 'admin/map-ads' && $method === 'GET') {
      ben_json(['ok'=>true,'items'=>ben_world_admin_map_ads($pdo,(int)($query['limit']??100))]);
    }
    if ($path === 'admin/map-ads' && $method === 'POST') {
      try {
        $id=ben_world_admin_create_map_ad($pdo,$adminId,$input);
        ben_json(['ok'=>true,'id'=>$id,'status'=>'draft']);
      } catch (DomainException $error) {
        ben_error($error->getMessage(),(int)$error->getCode() ?: 422,'INVALID_MAP_AD');
      }
    }
    if (preg_match('#^admin/map-ads/([1-9][0-9]*)/status$#',$path,$match) && $method==='POST') {
      try {
        ben_world_admin_set_map_ad_status($pdo,(int)$match[1],(string)($input['status']??''));
        ben_ok(['updated'=>true]);
      } catch (DomainException $error) {
        ben_error($error->getMessage(),(int)$error->getCode() ?: 422,'INVALID_MAP_AD_STATUS');
      }
    }
  }

  if ($path === 'map/featured-places' && $method === 'GET') {
    $viewerId = ben_optional_user_id($pdo);
    $remoteAddress = trim((string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    ben_enforce_rate_limit($pdo, 'world-featured-places-ip:' . hash('sha256', $remoteAddress), 180, 60);
    if ($viewerId > 0) {
      ben_enforce_rate_limit($pdo, 'world-featured-places-user:' . $viewerId, 120, 60);
    }
    try {
      ben_json(['ok' => true, 'items' => ben_world_map_featured_places($pdo, $query)]);
    } catch (DomainException $error) {
      ben_error($error->getMessage(), (int)$error->getCode() ?: 422, 'INVALID_FEATURED_PLACE_QUERY');
    }
  }

  if (str_starts_with($path, 'admin/map/featured-places')) {
    $adminId = ben_require_user_id($pdo);
    if (!ben_is_admin_user($adminId)) {
      ben_error('Yönetici yetkisi gerekli.', 403, 'ADMIN_REQUIRED');
    }
    ben_enforce_rate_limit($pdo, 'admin-featured-places:' . $adminId, 120, 3600);

    if ($path === 'admin/map/featured-places' && $method === 'GET') {
      ben_json(['ok' => true, 'items' => ben_world_admin_featured_places(
        $pdo,
        (int)($query['limit'] ?? 100)
      )]);
    }
    if ($path === 'admin/map/featured-places' && $method === 'POST') {
      try {
        $id = ben_world_admin_create_featured_place($pdo, $adminId, $input);
        ben_json(['ok' => true, 'id' => $id, 'status' => 'draft']);
      } catch (DomainException $error) {
        ben_error($error->getMessage(), (int)$error->getCode() ?: 422, 'INVALID_FEATURED_PLACE');
      }
    }
    if (preg_match('#^admin/map/featured-places/([1-9][0-9]*)/status$#', $path, $match) &&
        $method === 'POST') {
      try {
        ben_world_admin_set_featured_place_status(
          $pdo,
          (int)$match[1],
          (string)($input['status'] ?? '')
        );
        ben_ok(['updated' => true]);
      } catch (DomainException $error) {
        ben_error($error->getMessage(), (int)$error->getCode() ?: 422, 'INVALID_FEATURED_PLACE_STATUS');
      }
    }
  }

  if ($path === 'places/search' && $method === 'GET') {
    $remoteAddress = trim((string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    $ipIdentity = hash('sha256', $remoteAddress !== '' ? $remoteAddress : 'unknown');
    ben_enforce_rate_limit($pdo, 'world-place-search-ip:' . $ipIdentity, 60, 60);
    $viewerId = ben_optional_user_id($pdo);
    if ($viewerId > 0) {
      ben_enforce_rate_limit($pdo, 'world-place-search-user:' . $viewerId, 30, 60);
    }
    try {
      $places = ben_world_search_places(
        $pdo,
        (string)($query['q'] ?? ''),
        max(1, min(8, (int)($query['limit'] ?? 8)))
      );
    } catch (DomainException $error) {
      ben_error($error->getMessage(),422,'INVALID_PLACE_SEARCH');
    } catch (RuntimeException $error) {
      ben_error('Yer arama şu anda kullanılamıyor.',503,'PLACE_SEARCH_UNAVAILABLE');
    }
    ben_json(['ok'=>true,'places'=>$places,'attribution'=>'© OpenStreetMap contributors']);
  }

  if (($path === 'regions/resolve' || $path === 'regional/rooms') && $method === 'GET') {
    $remoteAddress = trim((string)($_SERVER['REMOTE_ADDR'] ?? 'unknown'));
    $ipIdentity = hash('sha256', $remoteAddress !== '' ? $remoteAddress : 'unknown');
    ben_enforce_rate_limit($pdo, 'world-region-ip:' . $ipIdentity, 180, 60);
    $viewerId = ben_optional_user_id($pdo);
    if ($viewerId > 0) ben_enforce_rate_limit($pdo, 'world-region-user:' . $viewerId, 120, 60);
    try {
      [$lat, $lng] = ben_world_coordinates_from_query($query);
    } catch (DomainException $error) {
      ben_error($error->getMessage(),422,'INVALID_WORLD_COORDINATES');
    }
    if ($path === 'regions/resolve') {
      $region = ben_world_resolve_region($pdo, $lat, $lng);
      ben_json(['ok'=>true,'region'=>$region['region'],'country'=>$region['country'],'lat'=>$lat,'lng'=>$lng]);
    }
    $room = ben_world_get_or_create_regional_room($pdo, $lat, $lng);
    ben_json(['ok'=>true,'room_id'=>$room['id'],'region'=>$room['name'],'country'=>$room['country'],'room'=>$room]);
  }
}
