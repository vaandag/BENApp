<?php
declare(strict_types=1);

/**
 * Transfer coins atomically. A failed debit/credit never leaves a partial transfer.
 */
function ben_send_coin_gift(PDO $pdo, int $senderId, int $recipientId, int $amount): void {
  if ($senderId <= 0 || $recipientId <= 0 || $recipientId === $senderId ||
      $amount <= 0 || $amount > 100000) {
    throw new DomainException('Geçerli hediye bilgisi gerekli.', 422);
  }

  $pdo->beginTransaction();
  try {
    $recipient = $pdo->prepare('SELECT 1 FROM users WHERE id=?');
    $recipient->execute([$recipientId]);
    if (!$recipient->fetchColumn()) {
      throw new DomainException('Hediye gönderilecek kullanıcı bulunamadı.', 404);
    }

    // Make the balance condition part of the UPDATE to avoid read-then-write races.
    $debit = $pdo->prepare(
      'UPDATE users SET coins=coins-? WHERE id=? AND coins>=?'
    );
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
      "INSERT INTO coin_transactions(from_user,to_user,amount,type) VALUES(?,?,?,'gift')"
    );
    $transaction->execute([$senderId, $recipientId, $amount]);
    $pdo->commit();
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}


/**
 * Send a fixed-catalog gift inside a live room. Wallet transfer and gift event
 * are committed together so a visible gift can never be recorded without
 * its coin transfer (or vice versa).
 */
function ben_send_live_gift(PDO $pdo, int $senderId, int $liveId, string $giftKey): array {
  $catalog = [
    'rose' => ['name' => 'Gül', 'amount' => 10],
    'star' => ['name' => 'Yıldız', 'amount' => 25],
    'diamond' => ['name' => 'Elmas', 'amount' => 100],
  ];
  if ($senderId <= 0 || $liveId <= 0 || !isset($catalog[$giftKey])) {
    throw new DomainException('Geçerli canlı hediyesi gerekli.', 422);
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

  $amount = (int)$catalog[$giftKey]['amount'];
  $pdo->beginTransaction();
  try {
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
      "INSERT INTO coin_transactions(from_user,to_user,amount,type) VALUES(?,?,?,'live_gift')"
    )->execute([$senderId, $receiverId, $amount]);

    $pdo->prepare(
      'INSERT INTO live_gifts(live_id,sender_id,receiver_id,gift_key,amount) VALUES(?,?,?,?,?)'
    )->execute([$liveId, $senderId, $receiverId, $giftKey, $amount]);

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
