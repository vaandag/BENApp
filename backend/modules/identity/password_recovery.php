<?php
declare(strict_types=1);

require_once __DIR__ . '/../../core/auth.php';

/**
 * Password recovery uses short-lived one-time codes. Only password hashes are
 * persisted; the clear code is sent once through the configured mail provider.
 */
function ben_password_recovery_mail_config(): array {
  $apiKey = trim((string)(getenv('BEN_RESEND_API_KEY') ?: ''));
  $from = trim((string)(getenv('BEN_MAIL_FROM') ?: ''));
  if ($apiKey === '' || $from === '') {
    throw new DomainException('BEN e-posta gönderim hizmeti sunucuda henüz yapılandırılmadı.', 503);
  }
  return ['api_key' => $apiKey, 'from' => $from];
}

function ben_send_password_recovery_email(string $email, string $code, string $username): void {
  $config = ben_password_recovery_mail_config();
  $safeName = htmlspecialchars($username, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
  $safeCode = htmlspecialchars($code, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
  $payload = json_encode([
    'from' => $config['from'],
    'to' => [$email],
    'subject' => 'BEN hesabın için şifre yenileme kodu',
    'text' => "Merhaba $username,\n\nBEN hesabının şifresini yenilemek için bu kodu kullan: $code\n\nKod 15 dakika geçerlidir. Bu isteği sen yapmadıysan e-postayı yok sayabilirsin.",
    'html' => '<div style="font-family:Arial,sans-serif;color:#111827;line-height:1.6">'
      . '<h2>BEN hesabı şifre yenileme</h2>'
      . '<p>Merhaba ' . $safeName . ',</p>'
      . '<p>Şifreni yenilemek için aşağıdaki tek kullanımlık kodu BEN uygulamasına gir:</p>'
      . '<p style="font-size:30px;font-weight:700;letter-spacing:8px">' . $safeCode . '</p>'
      . '<p>Bu kod 15 dakika geçerlidir. Bu isteği sen yapmadıysan e-postayı yok sayabilirsin.</p>'
      . '</div>',
  ], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
  if (!is_string($payload)) throw new RuntimeException('Password recovery email payload could not be encoded.');

  $context = stream_context_create(['http' => [
    'method' => 'POST',
    'header' => implode("\r\n", [
      'Authorization: Bearer ' . $config['api_key'],
      'Content-Type: application/json',
      'User-Agent: BENApp-API/1.0',
    ]),
    'content' => $payload,
    'timeout' => 12,
    'ignore_errors' => true,
  ]]);
  $response = @file_get_contents('https://api.resend.com/emails', false, $context);
  $status = 0;
  foreach (($http_response_header ?? []) as $header) {
    if (preg_match('#^HTTP/\S+\s+(\d{3})#i', $header, $match)) $status = (int)$match[1];
  }
  if ($response === false || $status < 200 || $status >= 300) {
    error_log('BEN password recovery email provider request failed (HTTP ' . $status . ').');
    throw new RuntimeException('Password recovery email could not be delivered.');
  }
}

function ben_request_password_recovery(PDO $pdo, string $email, ?callable $mailer = null): array {
  $email = strtolower(trim($email));
  if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
    throw new DomainException('Geçerli bir e-posta adresi gir.', 422);
  }
  // Check global provider configuration before account lookup to avoid
  // exposing whether an email address is registered.
  if ($mailer === null) ben_password_recovery_mail_config();

  $statement = $pdo->prepare('SELECT id, username FROM users WHERE email=? LIMIT 1');
  $statement->execute([$email]);
  $user = $statement->fetch(PDO::FETCH_ASSOC);
  if (!is_array($user)) return ['accepted' => true];

  $userId = (int)$user['id'];
  $code = str_pad((string)random_int(0, 99999999), 8, '0', STR_PAD_LEFT);
  $codeHash = password_hash($code, PASSWORD_DEFAULT);
  if (!is_string($codeHash) || $codeHash === '') {
    throw new RuntimeException('Password recovery code could not be hashed.');
  }

  $save = $pdo->prepare(
    "INSERT INTO password_recovery_codes(user_id,code_hash,attempts,expires_at)
     VALUES(?,?,0,datetime('now','+15 minutes'))
     ON CONFLICT(user_id) DO UPDATE SET
       code_hash=excluded.code_hash,
       attempts=0,
       expires_at=excluded.expires_at,
       created_at=CURRENT_TIMESTAMP"
  );
  $save->execute([$userId, $codeHash]);

  try {
    if ($mailer !== null) $mailer($email, $code, (string)$user['username']);
    else ben_send_password_recovery_email($email, $code, (string)$user['username']);
  } catch (Throwable $error) {
    $pdo->prepare('DELETE FROM password_recovery_codes WHERE user_id=? AND code_hash=?')
      ->execute([$userId, $codeHash]);
    throw new DomainException(
      'Şu anda doğrulama e-postası gönderilemedi. Daha sonra tekrar dene.',
      503,
      $error
    );
  }
  return ['accepted' => true];
}

function ben_complete_password_recovery(PDO $pdo, string $email, string $code, string $newPassword): array {
  $email = strtolower(trim($email));
  $code = trim($code);
  if (!filter_var($email, FILTER_VALIDATE_EMAIL) || !preg_match('/^\d{8}$/D', $code)) {
    throw new DomainException('Kod hatalı veya süresi dolmuş.', 422);
  }
  if (!ben_password_meets_policy($newPassword)) {
    throw new DomainException('Yeni şifre en az 8 karakter olmalı ve 72 baytı geçmemeli.', 422);
  }

  $pdo->beginTransaction();
  try {
    $userStatement = $pdo->prepare('SELECT id,password_hash FROM users WHERE email=? LIMIT 1');
    $userStatement->execute([$email]);
    $user = $userStatement->fetch(PDO::FETCH_ASSOC);
    if (!is_array($user)) throw new DomainException('Kod hatalı veya süresi dolmuş.', 422);

    $userId = (int)$user['id'];
    $recoveryStatement = $pdo->prepare(
      "SELECT code_hash,attempts FROM password_recovery_codes
       WHERE user_id=? AND expires_at>CURRENT_TIMESTAMP LIMIT 1"
    );
    $recoveryStatement->execute([$userId]);
    $recovery = $recoveryStatement->fetch(PDO::FETCH_ASSOC);
    if (!is_array($recovery) || (int)$recovery['attempts'] >= 5) {
      throw new DomainException('Kod hatalı veya süresi dolmuş.', 422);
    }

    if (!password_verify($code, (string)$recovery['code_hash'])) {
      $pdo->prepare('UPDATE password_recovery_codes SET attempts=attempts+1 WHERE user_id=? AND attempts<5')
        ->execute([$userId]);
      $pdo->commit();
      throw new DomainException('Kod hatalı veya süresi dolmuş.', 422);
    }

    $currentHash = (string)$user['password_hash'];
    if ($currentHash !== '' && password_verify($newPassword, $currentHash)) {
      throw new DomainException('Yeni şifren mevcut şifrenle aynı olamaz.', 422);
    }
    $newHash = password_hash($newPassword, PASSWORD_DEFAULT);
    if (!is_string($newHash) || $newHash === '') {
      throw new RuntimeException('New password hash could not be created.');
    }

    $update = $pdo->prepare('UPDATE users SET password_hash=? WHERE id=? AND password_hash=?');
    $update->execute([$newHash, $userId, $currentHash]);
    if ($update->rowCount() !== 1) {
      throw new DomainException('Şifre aynı anda başka bir işlemde değiştirilmiş.', 409);
    }
    $pdo->prepare('DELETE FROM sessions WHERE user_id=?')->execute([$userId]);
    $pdo->prepare('DELETE FROM password_recovery_codes WHERE user_id=?')->execute([$userId]);
    $pdo->commit();
    return ['password_reset' => true];
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}
