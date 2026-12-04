<?php
declare(strict_types=1);

/**
 * Dispatch BEN World region resolution and regional-room lookup/creation.
 * Query parameter names and response fields are unchanged.
 */
function ben_dispatch_world_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $query
): void {
if ($path === 'regions/resolve' && $method === 'GET') {
    $lat=(float)($query['lat']??0); $lng=(float)($query['lng']??0);
    if(abs($lat)>90||abs($lng)>180){http_response_code(422);echo json_encode(['ok'=>false,'message'=>'Geçersiz konum.']);exit;}
    $region=''; $country='TR';
    $url='https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat='.rawurlencode((string)$lat).'&lon='.rawurlencode((string)$lng).'&zoom=10&addressdetails=1';
    $ctx=stream_context_create(['http'=>['timeout'=>3,'header'=>"User-Agent: BENApp/1.0\r\nAccept: application/json\r\n"]]);
    $raw=@file_get_contents($url,false,$ctx); $geo=$raw?json_decode($raw,true):null;
    if(is_array($geo)&&isset($geo['address'])){ $a=$geo['address']; $region=(string)($a['city']??$a['town']??$a['municipality']??$a['county']??$a['state']??''); $country=(string)($a['country_code']??'tr'); }
    echo json_encode(['ok'=>true,'region'=>$region?:'Bölgesel BEN','country'=>strtoupper($country),'lat'=>$lat,'lng'=>$lng]);exit;
  }
  if ($path === 'regional/rooms' && $method === 'GET') {
    $lat=(float)($query['lat']??0); $lng=(float)($query['lng']??0);
    $url='https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat='.rawurlencode((string)$lat).'&lon='.rawurlencode((string)$lng).'&zoom=10&addressdetails=1';
    $ctx=stream_context_create(['http'=>['timeout'=>3,'header'=>"User-Agent: BENApp/1.0\r\nAccept: application/json\r\n"]]); $raw=@file_get_contents($url,false,$ctx); $geo=$raw?json_decode($raw,true):null; $a=is_array($geo)?($geo['address']??[]):[];
    $region=(string)($a['city']??$a['town']??$a['municipality']??$a['county']??$a['state']??'Bölgesel BEN'); $country=strtoupper((string)($a['country_code']??'tr')); $slug=strtolower(preg_replace('/[^a-z0-9]+/i','-',iconv('UTF-8','ASCII//TRANSLIT',$country.'-'.$region))); if($slug==='')$slug='tr-regional';
    $q=$pdo->prepare('INSERT OR IGNORE INTO regional_rooms(slug,name,country) VALUES(?,?,?)');$q->execute([$slug,$region,$country]);$q=$pdo->prepare('SELECT id,slug,name,country FROM regional_rooms WHERE slug=?');$q->execute([$slug]);$room=$q->fetch(); echo json_encode(['ok'=>true,'room_id'=>$room['id']??null,'region'=>$region,'country'=>$country,'room'=>$room]);exit;
  }
}
