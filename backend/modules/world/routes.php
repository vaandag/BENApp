<?php
declare(strict_types=1);

require_once __DIR__ . '/region_service.php';
require_once __DIR__ . '/map_ads.php';

/**
 * Dispatch BEN World region, place-search and sponsored map-ad routes.
 */
function ben_dispatch_world_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $query,
  array $input = []
): void {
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
