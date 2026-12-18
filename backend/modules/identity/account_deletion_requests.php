<?php
declare(strict_types=1);

/**
 * Public, email-verified account deletion for people who no longer have the
 * BEN app installed. A request never reveals whether an email is registered.
 *
 * The one-time code is hashed at rest, expires after 15 minutes, and can be
 * attempted at most five times. A successful confirmation consumes the code
 * before invoking the same account/data cleanup used by the in-app flow.
 */
function ben_send_account_deletion_email(string $email, string $code, string $username): void {
  $config = ben_password_recovery_mail_config();
  $safeName = htmlspecialchars($username, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
  $safeCode = htmlspecialchars($code, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');

  $payload = json_encode([
    'from' => $config['from'],
    'to' => [$email],
    'subject' => 'BEN hesabı silme talebini doğrula',
    'text' => "Merhaba $username,\n\nBEN hesabını ve ilişkili verilerini silmek için bu tek kullanımlık kodu hesap silme sayfasına gir: $code\n\nKod 15 dakika geçerlidir. Bu talebi sen başlatmadıysan e-postayı yok sayabilirsin; hesabın silinmez.",
    'html' => '<div style="font-family:Arial,sans-serif;color:#111827;line-height:1.6">'
      . '<h2>BEN hesap silme talebi</h2>'
      . '<p>Merhaba ' . $safeName . ',</p>'
      . '<p>BEN hesabını ve ilişkili verilerini silme talebini tamamlamak için aşağıdaki kodu hesap silme sayfasına gir:</p>'
      . '<p style="font-size:30px;font-weight:700;letter-spacing:8px">' . $safeCode . '</p>'
      . '<p>Bu kod 15 dakika geçerlidir. Bu talebi sen başlatmadıysan e-postayı yok sayabilirsin; hesabın silinmez.</p>'
      . '</div>',
  ], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);

  if (!is_string($payload)) {
    throw new RuntimeException('Account deletion email payload could not be encoded.');
  }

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
    if (preg_match('#^HTTP/\S+\s+(\d{3})#i', $header, $match)) {
      $status = (int)$match[1];
    }
  }
  if ($response === false || $status < 200 || $status >= 300) {
    error_log('BEN account deletion email provider request failed (HTTP ' . $status . ').');
    throw new RuntimeException('Account deletion email could not be delivered.');
  }
}

/**
 * Start an external deletion request. The mailer callback is injectable for
 * deterministic tests; production uses the configured Resend mail transport.
 */
function ben_request_external_account_deletion(
  PDO $pdo,
  string $email,
  ?callable $mailer = null
): array {
  $email = strtolower(trim($email));
  if (!filter_var($email, FILTER_VALIDATE_EMAIL)) {
    throw new DomainException('Geçerli bir e-posta adresi gir.', 422);
  }

  // Check delivery configuration before account lookup to avoid revealing
  // account existence when the outbound email provider is unavailable.
  if ($mailer === null) {
    ben_password_recovery_mail_config();
  }

  $statement = $pdo->prepare('SELECT id,username FROM users WHERE email=? LIMIT 1');
  $statement->execute([$email]);
  $user = $statement->fetch(PDO::FETCH_ASSOC);
  if (!is_array($user)) {
    return ['accepted' => true];
  }

  $userId = (int)$user['id'];
  $code = str_pad((string)random_int(0, 99999999), 8, '0', STR_PAD_LEFT);
  $codeHash = password_hash($code, PASSWORD_DEFAULT);
  if (!is_string($codeHash) || $codeHash === '') {
    throw new RuntimeException('Account deletion code could not be hashed.');
  }

  $save = $pdo->prepare(
    "INSERT INTO account_deletion_codes(user_id,code_hash,attempts,expires_at)
     VALUES(?,?,0,datetime('now','+15 minutes'))
     ON CONFLICT(user_id) DO UPDATE SET
       code_hash=excluded.code_hash,
       attempts=0,
       expires_at=excluded.expires_at,
       created_at=CURRENT_TIMESTAMP"
  );
  $save->execute([$userId, $codeHash]);

  try {
    if ($mailer !== null) {
      $mailer($email, $code, (string)$user['username']);
    } else {
      ben_send_account_deletion_email($email, $code, (string)$user['username']);
    }
  } catch (Throwable $error) {
    $pdo->prepare(
      'DELETE FROM account_deletion_codes WHERE user_id=? AND code_hash=?'
    )->execute([$userId, $codeHash]);
    throw new DomainException(
      'Şu anda doğrulama e-postası gönderilemedi. Daha sonra tekrar dene.',
      503,
      $error
    );
  }

  return ['accepted' => true];
}

/**
 * Verify the mailbox code, consume it once, then run the canonical data cleanup.
 */
function ben_complete_external_account_deletion(
  PDO $pdo,
  string $email,
  string $code,
  string $avatarDirectory,
  string $mediaDirectory
): array {
  $email = strtolower(trim($email));
  $code = trim($code);
  if (!filter_var($email, FILTER_VALIDATE_EMAIL) ||
      !preg_match('/^\d{8}$/D', $code)) {
    throw new DomainException('Kod hatalı veya süresi dolmuş.', 422);
  }

  $statement = $pdo->prepare(
    "SELECT u.id,c.code_hash,c.attempts
       FROM users u
       JOIN account_deletion_codes c ON c.user_id=u.id
      WHERE u.email=? AND c.expires_at>CURRENT_TIMESTAMP
      LIMIT 1"
  );
  $statement->execute([$email]);
  $request = $statement->fetch(PDO::FETCH_ASSOC);
  if (!is_array($request) || (int)$request['attempts'] >= 5) {
    throw new DomainException('Kod hatalı veya süresi dolmuş.', 422);
  }

  $userId = (int)$request['id'];
  $storedHash = (string)$request['code_hash'];
  if (!password_verify($code, $storedHash)) {
    $pdo->prepare(
      "UPDATE account_deletion_codes
          SET attempts=attempts+1
        WHERE user_id=? AND code_hash=? AND attempts<5
          AND expires_at>CURRENT_TIMESTAMP"
    )->execute([$userId, $storedHash]);
    throw new DomainException('Kod hatalı veya süresi dolmuş.', 422);
  }

  // A conditional DELETE makes the token single-use even if two confirmation
  // requests arrive at nearly the same time.
  $consume = $pdo->prepare(
    "DELETE FROM account_deletion_codes
      WHERE user_id=? AND code_hash=? AND attempts<5
        AND expires_at>CURRENT_TIMESTAMP"
  );
  $consume->execute([$userId, $storedHash]);
  if ($consume->rowCount() !== 1) {
    throw new DomainException('Kod hatalı veya süresi dolmuş.', 422);
  }

  ben_delete_account_data(
    $pdo,
    $userId,
    $avatarDirectory,
    $mediaDirectory
  );

  return ['deleted' => true];
}
