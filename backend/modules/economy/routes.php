<?php
declare(strict_types=1);

/**
 * Dispatch BEN Economy endpoints.
 * Coin gifts and live-room gifts keep the existing paths, rate limits,
 * wallet rules and success/error payloads.
 */
function ben_dispatch_economy_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input,
  array $query
): void {
  if (
    $path === 'live/gifts/catalog' ||
    $path === 'creator/earnings' ||
    preg_match('#^live/[0-9]+/gift$#', $path)
  ) {
    ben_require_live_broadcasting_enabled();
  }

  if ($path === 'coins/gift' && $method === 'POST') {
    $from = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'coin-gift-user:'.$from, 60, 3600);
    $to = (int)($input['to_user'] ?? 0);
    $amount = (int)($input['amount'] ?? 0);
    $idempotencyKey = $input['idempotency_key'] ?? null;
    if ($idempotencyKey !== null && !is_string($idempotencyKey)) {
      ben_error('İşlem anahtarı geçersiz.', 422, 'INVALID_IDEMPOTENCY_KEY');
    }
    try {
      ben_send_coin_gift($pdo, $from, $to, $amount, $idempotencyKey);
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 422,
        $status === 404 ? 'USER_NOT_FOUND' : 'INVALID_GIFT'
      );
    }
    ben_ok();
  }

  if ($path === 'live/gifts/catalog' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'live-gift-catalog-user:'.$uid, 300, 3600);
    ben_json(['gifts' => ben_live_gift_catalog()]);
  }

  if ($path === 'creator/earnings' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'creator-earnings-user:'.$uid, 120, 3600);
    $limit = max(1, min(100, (int)($query['limit'] ?? 30)));
    ben_json(ben_get_creator_earnings($pdo, $uid, $limit));
  }

  if ($path === 'coins/products' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'coin-products-user:'.$uid, 120, 3600);
    ben_json([
      'packages' => ben_coin_package_catalog(),
      'purchases_enabled' => false,
      'message' => 'Mağaza satın alma doğrulaması tamamlanana kadar jeton yükleme kapalıdır.',
    ]);
  }

  if ($path === 'coins/wallet' && $method === 'GET') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'coin-wallet-user:'.$uid, 120, 3600);
    try {
      ben_json(ben_get_coin_wallet($pdo, $uid));
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error($error->getMessage(), $status >= 400 && $status <= 599 ? $status : 422, 'WALLET_UNAVAILABLE');
    }
  }

  if ($path === 'coins/purchases/verify' && $method === 'POST') {
    ben_require_user_id($pdo);
    ben_error(
      'Mağaza satın alma doğrulaması henüz yapılandırılmadı. Jeton bakiyeniz değiştirilmedi.',
      503,
      'IAP_VERIFICATION_NOT_CONFIGURED'
    );
  }

  if (preg_match('#^live/(\\d+)/gift$#', $path, $m) && $method === 'POST') {
    $uid = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'live-gift-user:'.$uid, 90, 3600);
    $idempotencyKey = $input['idempotency_key'] ?? null;
    if ($idempotencyKey !== null && !is_string($idempotencyKey)) {
      ben_error('İşlem anahtarı geçersiz.', 422, 'INVALID_IDEMPOTENCY_KEY');
    }
    $rawQuantity = $input['quantity'] ?? 1;
    if (!is_int($rawQuantity) &&
        !(is_string($rawQuantity) && ctype_digit($rawQuantity))) {
      ben_error('Hediye adedi geçersiz.', 422, 'INVALID_GIFT_QUANTITY');
    }
    try {
      $result = ben_send_live_gift(
        $pdo,
        $uid,
        (int)$m[1],
        trim((string)($input['gift_key'] ?? '')),
        $idempotencyKey,
        (int)$rawQuantity
      );
    } catch (DomainException $error) {
      $status = (int)$error->getCode();
      ben_error(
        $error->getMessage(),
        $status >= 400 && $status <= 599 ? $status : 422,
        'LIVE_GIFT_FAILED'
      );
    }
    ben_json(['ok'=>true] + $result);
  }
}
