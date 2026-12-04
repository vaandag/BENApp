<?php
declare(strict_types=1);

/**
 * Dispatch authenticated avatar and media upload endpoints.
 * MIME allowlists, per-file limits, rate limits and URL behavior are preserved.
 */
function ben_dispatch_media_upload_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input
): void {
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
    $dir=dirname(__DIR__, 2).'/public/uploads/avatars';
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
    $allowed=['image/jpeg'=>'jpg','image/png'=>'png','image/webp'=>'webp','video/mp4'=>'mp4','video/quicktime'=>'mov','video/webm'=>'webm','audio/mpeg'=>'mp3','audio/mp4'=>'m4a','audio/aac'=>'aac','audio/wav'=>'wav','audio/ogg'=>'ogg','audio/flac'=>'flac'];
    if(!isset($allowed[$mime])){http_response_code(415);echo json_encode(['ok'=>false,'message'=>'Desteklenmeyen medya türü.']);exit;}
    if(str_starts_with($mime,'image/')&&$size>15*1024*1024){http_response_code(413);echo json_encode(['ok'=>false,'message'=>'Fotoğraf dosyası en fazla 15 MB olabilir.']);exit;}
    if(str_starts_with($mime,'audio/')&&$size>25*1024*1024){http_response_code(413);echo json_encode(['ok'=>false,'message'=>'Ses dosyası en fazla 25 MB olabilir.']);exit;}
    $dir=dirname(__DIR__, 2).'/storage/media';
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
}
