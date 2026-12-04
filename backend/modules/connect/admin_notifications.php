<?php
declare(strict_types=1);

/**
 * Search a small, privacy-safe set of accounts for the admin recipient picker.
 * The HTTP route must verify administrator access before calling this helper.
 *
 * @return array<int, array{id:int,username:string,avatar_url:string}>
 */
function ben_admin_search_users(PDO $pdo, string $query): array {
  $query = trim($query);
  if ($query === '') return [];

  $statement = $pdo->prepare(
    "SELECT id, username, avatar_url
     FROM users
     WHERE username LIKE ?
     ORDER BY username COLLATE NOCASE ASC, id ASC
     LIMIT 30"
  );
  $statement->execute(['%' . $query . '%']);
  return $statement->fetchAll(PDO::FETCH_ASSOC);
}

/**
 * Create a BEN announcement for all accounts or one selected account.
 * The caller must authenticate the admin and apply rate limiting.
 *
 * @return array{announcement_id:int,recipient_count:int}
 */
function ben_admin_send_announcement(
  PDO $pdo,
  int $adminId,
  string $audience,
  ?int $targetUserId,
  string $title,
  string $body
): array {
  $title = trim($title);
  $body = trim($body);

  if ($adminId <= 0) {
    throw new DomainException('Yönetici oturumu gerekli.', 401);
  }
  if (!in_array($audience, ['all', 'user'], true)) {
    throw new DomainException('Geçersiz bildirim hedefi.', 422);
  }
  if ($title === '' || strlen($title) > 200 || $body === '' || strlen($body) > 3000) {
    throw new DomainException('Başlık ve mesaj zorunlu. Başlık en fazla 200, mesaj 3000 bayt olabilir.', 422);
  }

  if ($audience === 'user') {
    if ($targetUserId === null || $targetUserId <= 0) {
      throw new DomainException('Bildirim gönderilecek kullanıcı seçilmedi.', 422);
    }
    $exists = $pdo->prepare('SELECT 1 FROM users WHERE id=?');
    $exists->execute([$targetUserId]);
    if (!$exists->fetchColumn()) {
      throw new DomainException('Seçilen kullanıcı bulunamadı.', 404);
    }
  }

  $notificationText = $title . "\n" . $body;
  $pdo->beginTransaction();
  try {
    // Create the announcement first so each inbox item has a stable destination.
    $history = $pdo->prepare(
      'INSERT INTO admin_announcements(admin_user_id,audience,target_user_id,title,body,recipient_count)
       VALUES(?,?,?,?,?,0)'
    );
    $history->execute([$adminId, $audience, $targetUserId, $title, $body]);
    $announcementId = (int)$pdo->lastInsertId();

    if ($audience === 'all') {
      $insert = $pdo->prepare(
        "INSERT INTO notifications(user_id,type,text,target_type,target_id,actor_user_id)
         SELECT id,'announcement',?,'announcement',?,? FROM users"
      );
      $insert->execute([$notificationText, $announcementId, $adminId]);
    } else {
      $insert = $pdo->prepare(
        "INSERT INTO notifications(user_id,type,text,target_type,target_id,actor_user_id)
         VALUES(?,'announcement',?,'announcement',?,?)"
      );
      $insert->execute([$targetUserId, $notificationText, $announcementId, $adminId]);
    }

    $count = $insert->rowCount();
    $pdo->prepare('UPDATE admin_announcements SET recipient_count=? WHERE id=?')
      ->execute([$count, $announcementId]);

    $pdo->commit();
    return ['announcement_id' => $announcementId, 'recipient_count' => $count];
  } catch (Throwable $error) {
    if ($pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
}


/**
 * Recent announcement audit log; call only after authorizing an administrator.
 *
 * @return array<int, array<string, mixed>>
 */
function ben_admin_announcement_history(PDO $pdo, int $limit = 50): array {
  $limit = max(1, min(100, $limit));
  $statement = $pdo->query(
    "SELECT a.id, a.audience, a.target_user_id, a.title, a.body,
            a.recipient_count, a.created_at,
            admin.username AS admin_username,
            target.username AS target_username
     FROM admin_announcements a
     LEFT JOIN users admin ON admin.id = a.admin_user_id
     LEFT JOIN users target ON target.id = a.target_user_id
     ORDER BY a.id DESC
     LIMIT " . $limit
  );
  return $statement->fetchAll(PDO::FETCH_ASSOC);
}
