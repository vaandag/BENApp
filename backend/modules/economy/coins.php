<?php
declare(strict_types=1);

function ben_economy_idempotency_key(?string $key): ?string {
  if ($key === null) return null;
  $key = trim($key);
  if (!preg_match('/^[A-Za-z0-9._:-]{12,128}$/', $key)) {
    throw new DomainException('İşlem anahtarı geçersiz.', 422);
  }
  return $key;
}

/** Transfer coins atomically. Repeated idempotency keys cannot debit twice. */
function ben_send_coin_gift(
  PDO $pdo,
  int $senderId,
  int $recipientId,
  int $amount,
  ?string $idempotencyKey = null
): void {
  if ($senderId <= 0 || $recipientId <= 0 || $recipientId === $senderId ||
      $amount <= 0 || $amount > 100000) {
    throw new DomainException('Geçerli hediye bilgisi gerekli.', 422);
  }
  $idempotencyKey = ben_economy_idempotency_key($idempotencyKey);

  $pdo->beginTransaction();
  try {
    if ($idempotencyKey !== null) {
      $existing = $pdo->prepare(
        'SELECT to_user,amount,type FROM coin_transactions
         WHERE from_user=? AND idempotency_key=? LIMIT 1'
      );
      $existing->execute([$senderId, $idempotencyKey]);
      $row = $existing->fetch(PDO::FETCH_ASSOC);
      if ($row) {
        if ($row['type'] !== 'gift' ||
            (int)$row['to_user'] !== $recipientId ||
            (int)$row['amount'] !== $amount) {
          throw new DomainException('İşlem anahtarı farklı bir coin işlemi için kullanılmış.', 409);
        }
        $pdo->commit();
        return;
      }
    }

    $recipient = $pdo->prepare('SELECT 1 FROM users WHERE id=?');
    $recipient->execute([$recipientId]);
    if (!$recipient->fetchColumn()) {
      throw new DomainException('Hediye gönderilecek kullanıcı bulunamadı.', 404);
    }

    $debit = $pdo->prepare('UPDATE users SET coins=coins-? WHERE id=? AND coins>=?');
    $debit->execute([$amount, $senderId, $amount]);
    if ($debit->rowCount() !== 1) {
      throw new DomainException('Yetersiz coin.', 422);
    }

    $credit = $pdo->prepare('UPDATE users SET coins=coins+? WHERE id=?');
    $credit->execute([$amount, $recipientId]);
    if ($credit->rowCount() !== 1) {
      throw new DomainException('Hediye gönderilecek kullanıcı bulunamadı.', 404);
    }

    $transaction = $pdo->prepare(
      "INSERT INTO coin_transactions(from_user,to_user,amount,type,idempotency_key)
       VALUES(?,?,?,'gift',?)"
    );
    $transaction->execute([$senderId, $recipientId, $amount, $idempotencyKey]);
    $pdo->commit();
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}

/**
 * Live gift debit, credit, ledger, gift event and notification are atomic.
 * A retry with the same request key returns the prior success without charging
 * the sender again, even if the live room has since ended.
 */
function ben_send_live_gift(
  PDO $pdo,
  int $senderId,
  int $liveId,
  string $giftKey,
  ?string $idempotencyKey = null
): array {
  $catalog = [
    'rose' => ['name' => 'Gül', 'amount' => 10],
    'star' => ['name' => 'Yıldız', 'amount' => 25],
    'diamond' => ['name' => 'Elmas', 'amount' => 100],
  ];
  if ($senderId <= 0 || $liveId <= 0 || !isset($catalog[$giftKey])) {
    throw new DomainException('Geçerli canlı hediyesi gerekli.', 422);
  }
  $idempotencyKey = ben_economy_idempotency_key($idempotencyKey);
  $amount = (int)$catalog[$giftKey]['amount'];

  $pdo->beginTransaction();
  try {
    if ($idempotencyKey !== null) {
      $existingTransaction = $pdo->prepare(
        'SELECT to_user,amount,type FROM coin_transactions
         WHERE from_user=? AND idempotency_key=? LIMIT 1'
      );
      $existingTransaction->execute([$senderId, $idempotencyKey]);
      $transaction = $existingTransaction->fetch(PDO::FETCH_ASSOC);
      if ($transaction) {
        $existingGift = $pdo->prepare(
          'SELECT live_id,receiver_id,gift_key,amount
           FROM live_gifts WHERE sender_id=? AND idempotency_key=? LIMIT 1'
        );
        $existingGift->execute([$senderId, $idempotencyKey]);
        $gift = $existingGift->fetch(PDO::FETCH_ASSOC);
        if ($transaction['type'] !== 'live_gift' ||
            (int)$transaction['amount'] !== $amount ||
            !$gift ||
            (int)$gift['live_id'] !== $liveId ||
            (int)$gift['receiver_id'] !== (int)$transaction['to_user'] ||
            $gift['gift_key'] !== $giftKey ||
            (int)$gift['amount'] !== $amount) {
          throw new DomainException('İşlem anahtarı farklı bir coin işlemi için kullanılmış.', 409);
        }

        $balance = $pdo->prepare('SELECT coins FROM users WHERE id=?');
        $balance->execute([$senderId]);
        $senderBalance = (int)$balance->fetchColumn();
        $pdo->commit();
        return [
          'gift' => $catalog[$giftKey]['name'],
          'gift_key' => $giftKey,
          'amount' => $amount,
          'sender_balance' => $senderBalance,
        ];
      }
    }

    $room = $pdo->prepare("SELECT user_id FROM lives WHERE id=? AND status='live'");
    $room->execute([$liveId]);
    $receiverId = (int)$room->fetchColumn();
    if ($receiverId <= 0) throw new DomainException('Canlı yayın sona ermiş.', 404);
    if ($receiverId === $senderId) {
      throw new DomainException('Kendi yayınına hediye gönderemezsin.', 422);
    }

    $peer = $pdo->prepare(
      "SELECT 1 FROM live_peers
       WHERE live_id=? AND user_id=? AND last_seen_at > datetime('now','-90 seconds')
       LIMIT 1"
    );
    $peer->execute([$liveId, $senderId]);
    if (!$peer->fetchColumn()) {
      throw new DomainException('Hediye göndermek için canlı yayına katılmış olmalısın.', 403);
    }

    $blocked = $pdo->prepare(
      'SELECT 1 FROM user_blocks
       WHERE (blocker_id=? AND blocked_id=?) OR (blocker_id=? AND blocked_id=?)'
    );
    $blocked->execute([$senderId, $receiverId, $receiverId, $senderId]);
    if ($blocked->fetchColumn()) {
      throw new DomainException('Engelleme nedeniyle hediye gönderilemez.', 403);
    }

    $debit = $pdo->prepare('UPDATE users SET coins=coins-? WHERE id=? AND coins>=?');
    $debit->execute([$amount, $senderId, $amount]);
    if ($debit->rowCount() !== 1) {
      throw new DomainException('Yetersiz coin bakiyesi.', 422);
    }

    $credit = $pdo->prepare('UPDATE users SET coins=coins+? WHERE id=?');
    $credit->execute([$amount, $receiverId]);
    if ($credit->rowCount() !== 1) {
      throw new DomainException('Yayıncı hesabı bulunamadı.', 404);
    }

    $pdo->prepare(
      "INSERT INTO coin_transactions(from_user,to_user,amount,type,idempotency_key)
       VALUES(?,?,?,'live_gift',?)"
    )->execute([$senderId, $receiverId, $amount, $idempotencyKey]);

    $pdo->prepare(
      'INSERT INTO live_gifts(live_id,sender_id,receiver_id,gift_key,amount,idempotency_key)
       VALUES(?,?,?,?,?,?)'
    )->execute([$liveId, $senderId, $receiverId, $giftKey, $amount, $idempotencyKey]);

    $who = $pdo->prepare('SELECT username FROM users WHERE id=?');
    $who->execute([$senderId]);
    $senderName = (string)$who->fetchColumn();
    $pdo->prepare(
      'INSERT INTO notifications(user_id,type,text,target_type,target_id,actor_user_id)
       VALUES(?,?,?,?,?,?)'
    )->execute([
      $receiverId,
      'live_gift',
      '@' . $senderName . ' canlı yayınında ' . $catalog[$giftKey]['name'] . ' gönderdi.',
      'live',
      $liveId,
      $senderId,
    ]);

    $balance = $pdo->prepare('SELECT coins FROM users WHERE id=?');
    $balance->execute([$senderId]);
    $senderBalance = (int)$balance->fetchColumn();

    $pdo->commit();
    return [
      'gift' => $catalog[$giftKey]['name'],
      'gift_key' => $giftKey,
      'amount' => $amount,
      'sender_balance' => $senderBalance,
    ];
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}
