<?php
declare(strict_types=1);

require_once __DIR__ . '/../trust/content_filter.php';

/**
 * BEN Clans: membership, moderation and member-only conversations.
 *
 * Public discovery is available to signed-in members. Clan messages and
 * membership management always require an active membership and server-side
 * role checks.
 */

function ben_clan_membership(PDO $pdo, int $clanId, int $userId): ?array {
  $statement = $pdo->prepare(
    'SELECT role,status FROM clan_members WHERE clan_id=? AND user_id=?'
  );
  $statement->execute([$clanId, $userId]);
  $row = $statement->fetch(PDO::FETCH_ASSOC);
  return is_array($row) ? $row : null;
}

function ben_clan_require_active_member(PDO $pdo, int $clanId, int $userId): array {
  $membership = ben_clan_membership($pdo, $clanId, $userId);
  if ($membership === null || $membership['status'] !== 'active') {
    ben_error('Bu klanın üyesi değilsin.', 403, 'CLAN_MEMBERSHIP_REQUIRED');
  }
  return $membership;
}

function ben_clan_require_manager(PDO $pdo, int $clanId, int $userId): array {
  $membership = ben_clan_require_active_member($pdo, $clanId, $userId);
  if (!in_array($membership['role'], ['owner', 'admin'], true)) {
    ben_error('Bu işlem için klan yöneticisi olmalısın.', 403, 'CLAN_MANAGER_REQUIRED');
  }
  return $membership;
}

/** @return array<string,mixed> */
function ben_clan_summary(PDO $pdo, int $clanId, int $viewerId): array {
  $statement = $pdo->prepare(
    "SELECT c.id,c.name,c.description,c.category,c.join_policy,c.owner_id,
            c.created_at,u.username AS owner_username,u.avatar_url AS owner_avatar_url,
            (SELECT COUNT(*) FROM clan_members cm
             WHERE cm.clan_id=c.id AND cm.status='active') AS member_count,
            (SELECT cm.status FROM clan_members cm
             WHERE cm.clan_id=c.id AND cm.user_id=?) AS membership_status,
            (SELECT cm.role FROM clan_members cm
             WHERE cm.clan_id=c.id AND cm.user_id=?) AS membership_role
     FROM clans c JOIN users u ON u.id=c.owner_id
     WHERE c.id=? AND c.status='active'"
  );
  $statement->execute([$viewerId, $viewerId, $clanId]);
  $clan = $statement->fetch(PDO::FETCH_ASSOC);
  if (!is_array($clan)) {
    ben_error('Klan bulunamadı.', 404, 'CLAN_NOT_FOUND');
  }
  foreach (['id', 'owner_id', 'member_count'] as $key) {
    $clan[$key] = (int)$clan[$key];
  }
  $clan['owner'] = [
    'id' => $clan['owner_id'],
    'username' => $clan['owner_username'],
    'avatar_url' => $clan['owner_avatar_url'],
  ];
  unset($clan['owner_username'], $clan['owner_avatar_url']);

  $membership = ben_clan_membership($pdo, $clanId, $viewerId);
  $isManager = $membership !== null &&
    $membership['status'] === 'active' &&
    in_array($membership['role'], ['owner', 'admin'], true);

  $members = $pdo->prepare(
    "SELECT cm.user_id,cm.role,cm.joined_at,u.username,u.avatar_url
     FROM clan_members cm JOIN users u ON u.id=cm.user_id
     WHERE cm.clan_id=? AND cm.status='active'
     ORDER BY CASE cm.role WHEN 'owner' THEN 0 WHEN 'admin' THEN 1 ELSE 2 END,
              cm.joined_at ASC
     LIMIT 100"
  );
  $members->execute([$clanId]);
  $clan['members'] = array_map(
    static function (array $member): array {
      $member['user_id'] = (int)$member['user_id'];
      return $member;
    },
    $members->fetchAll(PDO::FETCH_ASSOC)
  );

  $clan['pending_count'] = 0;
  if ($isManager) {
    $pending = $pdo->prepare(
      "SELECT COUNT(*) FROM clan_members WHERE clan_id=? AND status='pending'"
    );
    $pending->execute([$clanId]);
    $clan['pending_count'] = (int)$pending->fetchColumn();
  }

  return $clan;
}

/**
 * @return list<array<string,mixed>>
 */
function ben_clan_list(
  PDO $pdo,
  int $viewerId,
  string $search = '',
  string $scope = 'all'
): array {
  $search = trim($search);
  if (strlen($search) > 80) $search = substr($search, 0, 80);
  if (!in_array($scope, ['all', 'mine'], true)) $scope = 'all';

  $sql = "SELECT c.id,c.name,c.description,c.category,c.join_policy,c.owner_id,
                 c.created_at,u.username AS owner_username,u.avatar_url AS owner_avatar_url,
                 (SELECT COUNT(*) FROM clan_members cm
                  WHERE cm.clan_id=c.id AND cm.status='active') AS member_count,
                 (SELECT cm.status FROM clan_members cm
                  WHERE cm.clan_id=c.id AND cm.user_id=?) AS membership_status,
                 (SELECT cm.role FROM clan_members cm
                  WHERE cm.clan_id=c.id AND cm.user_id=?) AS membership_role
          FROM clans c JOIN users u ON u.id=c.owner_id
          WHERE c.status='active'
            AND (?='' OR c.name LIKE ? OR c.description LIKE ? OR c.category LIKE ?)";
  $params = [
    $viewerId, $viewerId,
    $search,
    '%' . $search . '%',
    '%' . $search . '%',
    '%' . $search . '%',
  ];
  if ($scope === 'mine') {
    $sql .= " AND EXISTS (
      SELECT 1 FROM clan_members own
      WHERE own.clan_id=c.id AND own.user_id=?
        AND own.status IN ('active','pending'))";
    $params[] = $viewerId;
  }
  $sql .= " ORDER BY
    CASE WHEN EXISTS (
      SELECT 1 FROM clan_members own
      WHERE own.clan_id=c.id AND own.user_id=? AND own.status='active'
    ) THEN 0 ELSE 1 END,
    member_count DESC,c.created_at DESC LIMIT 100";
  $params[] = $viewerId;

  $statement = $pdo->prepare($sql);
  $statement->execute($params);
  $rows = $statement->fetchAll(PDO::FETCH_ASSOC);
  foreach ($rows as &$row) {
    foreach (['id', 'owner_id', 'member_count'] as $key) {
      $row[$key] = (int)$row[$key];
    }
    $row['owner'] = [
      'id' => $row['owner_id'],
      'username' => $row['owner_username'],
      'avatar_url' => $row['owner_avatar_url'],
    ];
    unset($row['owner_username'], $row['owner_avatar_url']);
  }
  unset($row);
  return $rows;
}

function ben_dispatch_clan_routes(
  PDO $pdo,
  string $path,
  string $method,
  array $input,
  array $query
): void {
  if ($path === 'clans' && $method === 'GET') {
    $viewerId = ben_require_user_id($pdo);
    ben_json(ben_clan_list(
      $pdo,
      $viewerId,
      (string)($query['q'] ?? ''),
      (string)($query['scope'] ?? 'all')
    ));
  }

  if ($path === 'clans' && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    ben_enforce_rate_limit($pdo, 'clan-create-user:' . $userId, 3, 3600);

    $name = trim((string)($input['name'] ?? ''));
    $description = trim((string)($input['description'] ?? ''));
    $category = trim((string)($input['category'] ?? 'Genel'));
    $joinPolicy = (string)($input['join_policy'] ?? 'open');
    ben_trust_moderation_enforce($name, 'clan name');
    ben_trust_moderation_enforce($description, 'clan description');

    if (!preg_match('/^.{3,40}$/us', $name)) {
      ben_error('Klan adı 3-40 karakter arasında olmalı.', 422, 'INVALID_CLAN_NAME');
    }
    if (strlen($description) > 1200 || !preg_match('/^.{0,300}$/us', $description)) {
      ben_error('Klan açıklaması en fazla 300 karakter olmalı.', 422, 'INVALID_CLAN_DESCRIPTION');
    }
    if (!preg_match('/^.{2,32}$/us', $category)) {
      ben_error('Geçerli bir klan kategorisi seç.', 422, 'INVALID_CLAN_CATEGORY');
    }
    if (!in_array($joinPolicy, ['open', 'approval'], true)) {
      ben_error('Klan katılım ayarı geçersiz.', 422, 'INVALID_CLAN_JOIN_POLICY');
    }

    $pdo->beginTransaction();
    try {
      $insert = $pdo->prepare(
        'INSERT INTO clans(owner_id,name,description,category,join_policy)
         VALUES(?,?,?,?,?)'
      );
      $insert->execute([$userId, $name, $description, $category, $joinPolicy]);
      $clanId = (int)$pdo->lastInsertId();
      $pdo->prepare(
        "INSERT INTO clan_members(clan_id,user_id,role,status)
         VALUES(?,?,'owner','active')"
      )->execute([$clanId, $userId]);
      $pdo->commit();
      ben_json([
        'ok' => true,
        'clan' => ben_clan_summary($pdo, $clanId, $userId),
      ], 201);
    } catch (Throwable $error) {
      if ($pdo->inTransaction()) $pdo->rollBack();
      ben_error('Klan oluşturulamadı. Bilgileri kontrol edip tekrar dene.', 409, 'CLAN_CREATE_FAILED');
    }
  }

  if (preg_match('#^clans/(\\d+)$#', $path, $match) && $method === 'GET') {
    $userId = ben_require_user_id($pdo);
    ben_json(['clan' => ben_clan_summary($pdo, (int)$match[1], $userId)]);
  }

  if (preg_match('#^clans/(\\d+)/join$#', $path, $match) && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    $clanId = (int)$match[1];
    $clan = $pdo->prepare('SELECT join_policy FROM clans WHERE id=? AND status=\'active\'');
    $clan->execute([$clanId]);
    $policy = $clan->fetchColumn();
    if ($policy === false) ben_error('Klan bulunamadı.', 404, 'CLAN_NOT_FOUND');

    $existing = ben_clan_membership($pdo, $clanId, $userId);
    if ($existing !== null && $existing['status'] === 'active') {
      ben_json(['ok' => true, 'status' => 'active', 'message' => 'Zaten bu klanın üyesisin.']);
    }
    $status = $policy === 'approval' ? 'pending' : 'active';
    $pdo->prepare(
      "INSERT INTO clan_members(clan_id,user_id,role,status)
       VALUES(?,?,'member',?)
       ON CONFLICT(clan_id,user_id) DO UPDATE SET
         role='member',status=excluded.status,joined_at=CURRENT_TIMESTAMP,
         updated_at=CURRENT_TIMESTAMP"
    )->execute([$clanId, $userId, $status]);
    ben_json([
      'ok' => true,
      'status' => $status,
      'message' => $status === 'pending'
        ? 'Katılım isteğin klan yöneticilerine iletildi.'
        : 'Klana katıldın.',
    ]);
  }

  if (preg_match('#^clans/(\\d+)/leave$#', $path, $match) && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    $clanId = (int)$match[1];
    $membership = ben_clan_membership($pdo, $clanId, $userId);
    if ($membership === null) {
      ben_error('Klan üyeliği bulunamadı.', 404, 'CLAN_MEMBERSHIP_NOT_FOUND');
    }
    if ($membership['status'] === 'active' && $membership['role'] === 'owner') {
      ben_error('Klan kurucusu klanı kapatmalı veya sahipliği devretmeli.', 409, 'CLAN_OWNER_CANNOT_LEAVE');
    }
    $pdo->prepare('DELETE FROM clan_members WHERE clan_id=? AND user_id=?')->execute([$clanId, $userId]);
    ben_ok([
      'left' => true,
      'canceled_request' => $membership['status'] === 'pending',
    ]);
  }

  if (preg_match('#^clans/(\\d+)/close$#', $path, $match) && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    $clanId = (int)$match[1];
    $membership = ben_clan_require_active_member($pdo, $clanId, $userId);
    if ($membership['role'] !== 'owner') {
      ben_error('Bir klanı yalnızca kurucusu kapatabilir.', 403, 'CLAN_OWNER_REQUIRED');
    }
    $pdo->beginTransaction();
    try {
      $pdo->prepare('DELETE FROM clan_event_attendees WHERE clan_id=?')->execute([$clanId]);
      $pdo->prepare('DELETE FROM clan_events WHERE clan_id=?')->execute([$clanId]);
      $pdo->prepare('DELETE FROM clan_mission_contributions WHERE clan_id=?')->execute([$clanId]);
      $pdo->prepare('DELETE FROM clan_missions WHERE clan_id=?')->execute([$clanId]);
      $pdo->prepare('DELETE FROM clan_messages WHERE clan_id=?')->execute([$clanId]);
      $pdo->prepare('DELETE FROM clan_members WHERE clan_id=?')->execute([$clanId]);
      $pdo->prepare('DELETE FROM clans WHERE id=? AND owner_id=?')->execute([$clanId, $userId]);
      $pdo->commit();
      ben_ok(['closed' => true]);
    } catch (Throwable $error) {
      if ($pdo->inTransaction()) $pdo->rollBack();
      ben_error('Klan kapatılamadı. Tekrar dene.', 500, 'CLAN_CLOSE_FAILED');
    }
  }

  if (preg_match('#^clans/(\\d+)/messages$#', $path, $match)) {
    $userId = ben_require_user_id($pdo);
    $clanId = (int)$match[1];
    ben_clan_require_active_member($pdo, $clanId, $userId);

    if ($method === 'GET') {
      $messages = $pdo->prepare(
        'SELECT id,clan_id,user_id,body,created_at,username,avatar_url
         FROM (
           SELECT m.id,m.clan_id,m.user_id,m.body,m.created_at,
                  u.username,u.avatar_url
           FROM clan_messages m JOIN users u ON u.id=m.user_id
           WHERE m.clan_id=?
           ORDER BY m.id DESC LIMIT 80
         ) recent
         ORDER BY id ASC'
      );
      $messages->execute([$clanId]);
      ben_json($messages->fetchAll(PDO::FETCH_ASSOC));
    }

    if ($method === 'POST') {
      $body = trim((string)($input['body'] ?? ''));
      ben_trust_moderation_enforce($body, 'clan message');
      if (!preg_match('/^.{1,1000}$/us', $body)) {
        ben_error('Klan mesajı 1-1000 karakter arasında olmalı.', 422, 'INVALID_CLAN_MESSAGE');
      }
      ben_enforce_rate_limit($pdo, 'clan-message-user:' . $userId, 90, 3600);
      $insert = $pdo->prepare(
        'INSERT INTO clan_messages(clan_id,user_id,body) VALUES(?,?,?)'
      );
      $insert->execute([$clanId, $userId, $body]);
      ben_json(['ok' => true, 'id' => (int)$pdo->lastInsertId()]);
    }
  }

  if (preg_match('#^clans/(\\d+)/requests$#', $path, $match) && $method === 'GET') {
    $userId = ben_require_user_id($pdo);
    $clanId = (int)$match[1];
    ben_clan_require_manager($pdo, $clanId, $userId);
    $requests = $pdo->prepare(
      "SELECT cm.user_id,u.username,u.avatar_url,cm.joined_at AS requested_at
       FROM clan_members cm JOIN users u ON u.id=cm.user_id
       WHERE cm.clan_id=? AND cm.status='pending'
       ORDER BY cm.joined_at ASC LIMIT 100"
    );
    $requests->execute([$clanId]);
    $rows = $requests->fetchAll(PDO::FETCH_ASSOC);
    foreach ($rows as &$row) $row['user_id'] = (int)$row['user_id'];
    unset($row);
    ben_json($rows);
  }

  if (preg_match('#^clans/(\\d+)/requests/(\\d+)$#', $path, $match) && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    $clanId = (int)$match[1];
    $targetUserId = (int)$match[2];
    ben_clan_require_manager($pdo, $clanId, $userId);
    $decision = (string)($input['decision'] ?? '');
    if (!in_array($decision, ['approve', 'reject'], true) || $targetUserId <= 0) {
      ben_error('Katılım isteği kararı geçersiz.', 422, 'INVALID_CLAN_REQUEST_DECISION');
    }
    $pending = $pdo->prepare(
      "SELECT 1 FROM clan_members WHERE clan_id=? AND user_id=? AND status='pending'"
    );
    $pending->execute([$clanId, $targetUserId]);
    if (!$pending->fetchColumn()) {
      ben_error('Bekleyen katılım isteği bulunamadı.', 404, 'CLAN_REQUEST_NOT_FOUND');
    }
    if ($decision === 'approve') {
      $pdo->prepare(
        "UPDATE clan_members SET status='active',joined_at=CURRENT_TIMESTAMP,
         updated_at=CURRENT_TIMESTAMP WHERE clan_id=? AND user_id=? AND status='pending'"
      )->execute([$clanId, $targetUserId]);
      ben_ok(['approved' => true]);
    }
    $pdo->prepare(
      "DELETE FROM clan_members WHERE clan_id=? AND user_id=? AND status='pending'"
    )->execute([$clanId, $targetUserId]);
    ben_ok(['rejected' => true]);
  }

  if (preg_match('#^clans/(\\d+)/members/(\\d+)/role$#', $path, $match) && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    $clanId = (int)$match[1];
    $targetUserId = (int)$match[2];
    $membership = ben_clan_require_active_member($pdo, $clanId, $userId);
    if ($membership['role'] !== 'owner') {
      ben_error('Yönetici atamasını yalnızca klan kurucusu yapabilir.', 403, 'CLAN_OWNER_REQUIRED');
    }
    $role = (string)($input['role'] ?? '');
    if (!in_array($role, ['admin', 'member'], true) || $targetUserId === $userId) {
      ben_error('Klan rolü geçersiz.', 422, 'INVALID_CLAN_ROLE');
    }
    $target = ben_clan_membership($pdo, $clanId, $targetUserId);
    if ($target === null || $target['status'] !== 'active' || $target['role'] === 'owner') {
      ben_error('Aktif klan üyesi bulunamadı.', 404, 'CLAN_MEMBER_NOT_FOUND');
    }
    $pdo->prepare(
      'UPDATE clan_members SET role=?,updated_at=CURRENT_TIMESTAMP
       WHERE clan_id=? AND user_id=?'
    )->execute([$role, $clanId, $targetUserId]);
    ben_ok(['role' => $role]);
  }

  if (preg_match('#^clans/(\\d+)/members/(\\d+)/remove$#', $path, $match) && $method === 'POST') {
    $userId = ben_require_user_id($pdo);
    $clanId = (int)$match[1];
    $targetUserId = (int)$match[2];
    ben_clan_require_manager($pdo, $clanId, $userId);
    $target = ben_clan_membership($pdo, $clanId, $targetUserId);
    if ($target === null || $target['status'] !== 'active') {
      ben_error('Aktif üye bulunamadı.', 404, 'CLAN_MEMBER_NOT_FOUND');
    }
    if (in_array($target['role'], ['owner', 'admin'], true) || $targetUserId === $userId) {
      ben_error('Kurucu veya yönetici bu işlemle çıkarılamaz.', 403, 'CLAN_MEMBER_PROTECTED');
    }
    $pdo->prepare('DELETE FROM clan_members WHERE clan_id=? AND user_id=?')->execute([$clanId, $targetUserId]);
    ben_ok(['removed' => true]);
  }
}
