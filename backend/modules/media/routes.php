<?php
declare(strict_types=1);

require_once __DIR__ . '/../../core/auth.php';
require_once __DIR__ . '/../trust/media_moderation.php';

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
        $uid = ben_session_user_id($pdo, ben_bearer_token() ?? '');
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
    try {
      $moderation = ben_trust_moderate_media_upload($tmp, $mime);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 503;
      ben_error($error->getMessage(), $status, 'MEDIA_MODERATION_UNAVAILABLE');
    }
    if (($moderation['decision'] ?? '') !== 'allow') {
      ben_error('Profil fotoğrafı BEN topluluk kurallarına uygun görünmüyor veya otomatik olarak doğrulanamadı.', 422, 'MEDIA_CONTENT_REJECTED');
    }
    $dir=dirname(__DIR__, 2).'/public/uploads/avatars';
    if(!is_dir($dir)&&!mkdir($dir,0775,true)&&!is_dir($dir)){http_response_code(500);echo json_encode(['ok'=>false,'message'=>'Yükleme klasörü oluşturulamadı.']);exit;}
    $name='u_'.$uid.'_'.bin2hex(random_bytes(8)).'.'.$extensions[$mime];
    $target=$dir.'/'.$name;
    if(!move_uploaded_file($tmp,$target)){http_response_code(500);echo json_encode(['ok'=>false,'message'=>'Profil fotoğrafı kaydedilemedi.']);exit;}
    $scheme=(!empty($_SERVER['HTTPS'])&&$_SERVER['HTTPS']!=='off')?'https':'http';$url=$scheme.'://'.($_SERVER['HTTP_HOST']??'localhost').'/uploads/avatars/'.rawurlencode($name);echo json_encode(['ok'=>true,'url'=>$url]);exit;
  }
  if ($path === 'uploads/media' && $method === 'POST') {
    $uid = ben_session_user_id($pdo, ben_bearer_token() ?? '');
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
    $uploadId=trim((string)($_SERVER['HTTP_X_UPLOAD_ID']??''));
    if($uploadId!=='' && (strlen($uploadId)>128 || !preg_match('/^[A-Za-z0-9._:-]+$/',$uploadId))){
      http_response_code(422);echo json_encode(['ok'=>false,'message'=>'Medya yükleme anahtarı geçersiz.','code'=>'INVALID_UPLOAD_ID']);exit;
    }
    $dir=dirname(__DIR__, 2).'/storage/media';
    if(!is_dir($dir)&&!mkdir($dir,0775,true)&&!is_dir($dir)){http_response_code(500);echo json_encode(['ok'=>false,'message'=>'Güvenli medya klasörü oluşturulamadı.']);exit;}
    try {
      $name=$uploadId!==''
        ? ben_media_upload_filename($uid,$uploadId,$allowed[$mime])
        : 'u_'.$uid.'_'.bin2hex(random_bytes(10)).'.'.$allowed[$mime];
    } catch (InvalidArgumentException $error) {
      http_response_code(422);echo json_encode(['ok'=>false,'message'=>'Medya yükleme anahtarı geçersiz.','code'=>'INVALID_UPLOAD_ID']);exit;
    }
    $target=$dir.'/'.$name;
    $incomingHash=hash_file('sha256',$tmp);
    if(!is_string($incomingHash)){
      ben_error('Medya güvenlik özeti oluşturulamadı.',503,'MEDIA_HASH_FAILED');
    }
    if (str_starts_with($mime, 'image/') || str_starts_with($mime, 'video/')) {
      $previousDecision = ben_trust_media_asset_previous_decision($pdo, $uid, $incomingHash);
      if ($previousDecision !== null) {
        $code = $previousDecision['status'] === 'review'
          ? 'MEDIA_REVIEW_REQUIRED'
          : 'MEDIA_CONTENT_REJECTED';
        $message = $code === 'MEDIA_REVIEW_REQUIRED'
          ? 'Bu dosya daha önce şüpheli olarak işaretlendi ve yönetici incelemesinde bekliyor.'
          : 'Bu dosya daha önce BEN topluluk kurallarına uygun bulunmadı.';
        ben_error($message, 422, $code);
      }
    }
    if($uploadId!=='' && is_file($target)){
      $existingSize=filesize($target);
      $existingHash=hash_file('sha256',$target);
      $existingMime=ben_detect_mime($target);
      if(
        $existingSize===$size &&
        is_string($existingHash) &&
        hash_equals($existingHash,$incomingHash) &&
        $existingMime===$mime
      ){
        if (!ben_trust_media_asset_is_approved($pdo, $uid, '/api/media/'.$name)) {
          ben_error('Bu medya için onaylı güvenlik kaydı bulunamadı. Dosyayı yeniden seçip yükle.', 422, 'MEDIA_MODERATION_STATE_MISSING');
        }
        // Return an idempotent URL only when the previous upload was approved.
        $requestPath=parse_url($_SERVER['REQUEST_URI']??'/api/uploads/media',PHP_URL_PATH)?:'/api/uploads/media';
        $apiPrefix=preg_replace('#/uploads/media/?$#','',$requestPath)?:'/api';
        $url=rtrim($apiPrefix,'/').'/media/'.rawurlencode($name);
        echo json_encode(['ok'=>true,'url'=>$url,'moderation'=>'approved']);exit;
      }
      http_response_code(409);echo json_encode(['ok'=>false,'message'=>'Bu anı için farklı içerikte medya yüklenmiş.','code'=>'UPLOAD_ID_CONFLICT']);exit;
    }

    try {
      $moderation = ben_trust_moderate_media_upload($tmp, $mime);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      $status = $status >= 400 && $status <= 599 ? $status : 503;
      ben_error($error->getMessage(), $status, 'MEDIA_MODERATION_UNAVAILABLE');
    }
    if (($moderation['decision'] ?? '') !== 'allow') {
      if (($moderation['decision'] ?? '') === 'review') {
        $quarantineDirectory = dirname($dir) . '/media_quarantine';
        if (!is_dir($quarantineDirectory) &&
            !mkdir($quarantineDirectory, 0700, true) &&
            !is_dir($quarantineDirectory)) {
          ben_error('Şüpheli medya güvenli inceleme alanına alınamadı.', 503, 'MEDIA_QUARANTINE_UNAVAILABLE');
        }
        $quarantineTarget = $quarantineDirectory . '/' . $name;
        if (is_file($quarantineTarget)) {
          $quarantineHash = hash_file('sha256', $quarantineTarget);
          if (!is_string($quarantineHash) || !hash_equals($incomingHash, $quarantineHash)) {
            ben_error('Bu medya inceleme anahtarı başka bir dosyayla kullanılmış.', 409, 'UPLOAD_ID_CONFLICT');
          }
          @unlink($tmp);
        } elseif (!move_uploaded_file($tmp, $quarantineTarget)) {
          ben_error('Şüpheli medya güvenli inceleme alanına taşınamadı.', 503, 'MEDIA_QUARANTINE_FAILED');
        }
        try {
          ben_trust_media_asset_record($pdo, $uid, $name, $incomingHash, $mime, $moderation);
        } catch (Throwable $error) {
          @unlink($quarantineTarget);
          throw $error;
        }
        ben_error(
          'Medya otomatik olarak net doğrulanamadı. Yayınlanmadan yönetici incelemesine alındı.',
          422,
          'MEDIA_REVIEW_REQUIRED'
        );
      }

      ben_trust_media_asset_record($pdo, $uid, $name, $incomingHash, $mime, $moderation);
      ben_error(
        'Bu fotoğraf veya video BEN topluluk kurallarına uygun görünmüyor.',
        422,
        'MEDIA_CONTENT_REJECTED'
      );
    }

    if(!move_uploaded_file($tmp,$target)){http_response_code(500);echo json_encode(['ok'=>false,'message'=>'Medya kaydedilemedi.']);exit;}
    try {
      ben_trust_media_asset_record($pdo, $uid, $name, $incomingHash, $mime, $moderation);
    } catch (Throwable $error) {
      @unlink($target);
      throw $error;
    }
    $requestPath=parse_url($_SERVER['REQUEST_URI']??'/api/uploads/media',PHP_URL_PATH)?:'/api/uploads/media';
    $apiPrefix=preg_replace('#/uploads/media/?$#','',$requestPath)?:'/api';
    // Return a relative path so clients resolve it against their configured API
    // origin; never trust the inbound Host header for an authenticated media URL.
    $url=rtrim($apiPrefix,'/').'/media/'.rawurlencode($name);
    echo json_encode(['ok'=>true,'url'=>$url,'moderation'=>'approved']);exit;
  }
}

/**
 * Stream a protected media object, including byte-range requests.
 * Ownership/privacy checks and response headers are preserved.
 */
function ben_dispatch_media_stream(
  PDO $pdo,
  string $path,
  string $method,
  string $privateMediaDir
): void {
if (preg_match('#^admin/media-moderation/([A-Za-z0-9._-]{1,200})/preview$#', $path, $reviewMatch) && $method === 'GET') {
    $viewerId = ben_require_user_id($pdo);
    if (!ben_is_admin_user($viewerId)) ben_error('Yönetici yetkisi gerekli.', 403, 'ADMIN_REQUIRED');

    $filename = $reviewMatch[1];
    $query = $pdo->prepare(
      "SELECT mime FROM media_moderation_assets WHERE filename=? AND status='review' LIMIT 1"
    );
    $query->execute([$filename]);
    $mime = $query->fetchColumn();
    $allowedPreviewMimes = [
      'image/jpeg', 'image/png', 'image/webp',
      'video/mp4', 'video/quicktime', 'video/webm',
    ];
    if (!is_string($mime) || !in_array($mime, $allowedPreviewMimes, true)) {
      ben_error('İncelenecek medya bulunamadı.', 404, 'MEDIA_REVIEW_NOT_FOUND');
    }

    $quarantineDirectory = realpath(dirname($privateMediaDir) . '/media_quarantine');
    if ($quarantineDirectory === false) ben_error('Medya inceleme deposu bulunamadı.', 404, 'MEDIA_REVIEW_NOT_FOUND');
    $mediaFile = realpath($quarantineDirectory . DIRECTORY_SEPARATOR . $filename);
    if ($mediaFile === false || dirname($mediaFile) !== $quarantineDirectory ||
        !is_file($mediaFile) || !is_readable($mediaFile)) {
      ben_error('İncelenecek medya dosyası bulunamadı.', 404, 'MEDIA_REVIEW_NOT_FOUND');
    }

    $size = filesize($mediaFile);
    if ($size === false) ben_error('Medya dosyası okunamadı.', 500, 'MEDIA_READ_FAILED');
    header_remove('Content-Type');
    header('Content-Type: ' . $mime);
    header('X-Content-Type-Options: nosniff');
    header('Cache-Control: private, no-store');
    header('Content-Disposition: inline; filename="' . rawurlencode($filename) . '"');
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
    if ($handle === false) ben_error('Medya dosyası açılamadı.', 500, 'MEDIA_READ_FAILED');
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
}
