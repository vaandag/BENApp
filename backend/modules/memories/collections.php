<?php
declare(strict_types=1);

function ben_collection_fetch(PDO $pdo, int $userId, int $collectionId): ?array {
  $statement = $pdo->prepare(
    'SELECT c.id, c.user_id, c.name, c.description, c.is_favorite, c.legacy_id,
            c.is_public, c.share_slug, c.created_at, c.updated_at,
            (SELECT COUNT(*) FROM memory_collection_items i WHERE i.collection_id=c.id) AS item_count
     FROM memory_collections c WHERE c.id=? AND c.user_id=?'
  );
  $statement->execute([$collectionId, $userId]);
  $row = $statement->fetch(PDO::FETCH_ASSOC);
  if (!$row) return null;
  $row['id'] = (int)$row['id'];
  $row['user_id'] = (int)$row['user_id'];
  $row['is_favorite'] = (bool)$row['is_favorite'];
  $row['is_public'] = (bool)$row['is_public'];
  $row['item_count'] = (int)$row['item_count'];
  return $row;
}

function ben_collection_list(PDO $pdo, int $userId): array {
  $statement = $pdo->prepare(
    'SELECT c.id, c.user_id, c.name, c.description, c.is_favorite, c.legacy_id,
            c.is_public, c.share_slug, c.created_at, c.updated_at,
            (SELECT COUNT(*) FROM memory_collection_items i WHERE i.collection_id=c.id) AS item_count
     FROM memory_collections c WHERE c.user_id=?
     ORDER BY c.is_favorite DESC, c.updated_at DESC, c.id DESC'
  );
  $statement->execute([$userId]);
  $rows = $statement->fetchAll(PDO::FETCH_ASSOC);
  foreach ($rows as &$row) {
    $row['id'] = (int)$row['id'];
    $row['user_id'] = (int)$row['user_id'];
    $row['is_favorite'] = (bool)$row['is_favorite'];
    $row['is_public'] = (bool)$row['is_public'];
    $row['item_count'] = (int)$row['item_count'];
  }
  unset($row);
  return $rows;
}

function ben_collection_validate_fields(array $input): array {
  $name = trim((string)($input['name'] ?? ''));
  $description = trim((string)($input['description'] ?? ''));
  $nameLength = function_exists('mb_strlen') ? mb_strlen($name, 'UTF-8') : strlen($name);
  $descriptionLength = function_exists('mb_strlen') ? mb_strlen($description, 'UTF-8') : strlen($description);
  if ($name === '' || $nameLength > 80) {
    throw new DomainException('Koleksiyon adı 1-80 karakter olmalı.', 422);
  }
  if ($descriptionLength > 500) {
    throw new DomainException('Koleksiyon açıklaması en fazla 500 karakter olabilir.', 422);
  }
  return [
    'name' => $name,
    'description' => $description !== '' ? $description : null,
    'is_favorite' => !empty($input['is_favorite']) ? 1 : 0,
  ];
}

function ben_collection_create(PDO $pdo, int $userId, array $input): array {
  $fields = ben_collection_validate_fields($input);
  $statement = $pdo->prepare(
    'INSERT INTO memory_collections(user_id,name,description,is_favorite) VALUES(?,?,?,?)'
  );
  $statement->execute([$userId, $fields['name'], $fields['description'], $fields['is_favorite']]);
  $row = ben_collection_fetch($pdo, $userId, (int)$pdo->lastInsertId());
  if (!$row) throw new RuntimeException('Created collection could not be read back.');
  return $row;
}

function ben_collection_update(PDO $pdo, int $userId, int $collectionId, array $input): array {
  if (!ben_collection_fetch($pdo, $userId, $collectionId)) {
    throw new DomainException('Koleksiyon bulunamadı.', 404);
  }
  $fields = ben_collection_validate_fields($input);
  $statement = $pdo->prepare(
    'UPDATE memory_collections
     SET name=?, description=?, is_favorite=?, updated_at=CURRENT_TIMESTAMP
     WHERE id=? AND user_id=?'
  );
  $statement->execute([$fields['name'], $fields['description'], $fields['is_favorite'], $collectionId, $userId]);
  $row = ben_collection_fetch($pdo, $userId, $collectionId);
  if (!$row) throw new RuntimeException('Updated collection could not be read back.');
  return $row;
}

function ben_collection_delete(PDO $pdo, int $userId, int $collectionId): void {
  $statement = $pdo->prepare('DELETE FROM memory_collections WHERE id=? AND user_id=?');
  $statement->execute([$collectionId, $userId]);
  if ($statement->rowCount() < 1) throw new DomainException('Koleksiyon bulunamadı.', 404);
}

function ben_collection_owned_memory_id(PDO $pdo, int $userId, string $reference): ?int {
  $reference = trim($reference);
  if ($reference === '' || strlen($reference) > 160) return null;
  $statement = $pdo->prepare(
    "SELECT id FROM memories
     WHERE user_id=? AND entry_format='post'
       AND (expires_at IS NULL OR expires_at>CURRENT_TIMESTAMP)
       AND (CAST(id AS TEXT)=? OR client_id=?) LIMIT 1"
  );
  $statement->execute([$userId, $reference, $reference]);
  $id = $statement->fetchColumn();
  return $id === false ? null : (int)$id;
}

function ben_collection_add_memory(PDO $pdo, int $userId, int $collectionId, string $memoryReference): void {
  if (!ben_collection_fetch($pdo, $userId, $collectionId)) {
    throw new DomainException('Koleksiyon bulunamadı.', 404);
  }
  $memoryId = ben_collection_owned_memory_id($pdo, $userId, $memoryReference);
  if ($memoryId === null) {
    throw new DomainException('Bu anı koleksiyona ekleme yetkin yok veya anı artık erişilebilir değil.', 404);
  }
  $statement = $pdo->prepare(
    'INSERT OR IGNORE INTO memory_collection_items(collection_id,memory_id) VALUES(?,?)'
  );
  $statement->execute([$collectionId, $memoryId]);
  $pdo->prepare(
    'UPDATE memory_collections SET updated_at=CURRENT_TIMESTAMP WHERE id=? AND user_id=?'
  )->execute([$collectionId, $userId]);
}

function ben_collection_remove_memory(PDO $pdo, int $userId, int $collectionId, int $memoryId): void {
  if (!ben_collection_fetch($pdo, $userId, $collectionId)) {
    throw new DomainException('Koleksiyon bulunamadı.', 404);
  }
  $statement = $pdo->prepare(
    'DELETE FROM memory_collection_items
     WHERE collection_id=? AND memory_id=?
       AND EXISTS (SELECT 1 FROM memories m WHERE m.id=memory_collection_items.memory_id AND m.user_id=?)'
  );
  $statement->execute([$collectionId, $memoryId, $userId]);
  $pdo->prepare(
    'UPDATE memory_collections SET updated_at=CURRENT_TIMESTAMP WHERE id=? AND user_id=?'
  )->execute([$collectionId, $userId]);
}

function ben_collection_import_legacy(PDO $pdo, int $userId, array $collections): array {
  if (count($collections) > 100) {
    throw new DomainException('Tek aktarımda en fazla 100 koleksiyon aktarılabilir.', 422);
  }
  $startedTransaction = !$pdo->inTransaction();
  if ($startedTransaction) $pdo->beginTransaction();
  $created = 0;
  $membershipsAdded = 0;

  try {
    foreach ($collections as $item) {
      if (!is_array($item)) {
        throw new DomainException('Koleksiyon aktarım kaydı geçersiz.', 422);
      }
      $legacyId = trim((string)($item['legacy_id'] ?? ''));
      if ($legacyId === '' || strlen($legacyId) > 64) {
        throw new DomainException('Eski koleksiyon kimliği geçersiz.', 422);
      }
      $fields = ben_collection_validate_fields($item);
      $lookup = $pdo->prepare(
        'SELECT id FROM memory_collections WHERE user_id=? AND legacy_id=? LIMIT 1'
      );
      $lookup->execute([$userId, $legacyId]);
      $collectionId = $lookup->fetchColumn();
      if ($collectionId === false) {
        $insert = $pdo->prepare(
          'INSERT INTO memory_collections(user_id,name,description,is_favorite,legacy_id)
           VALUES(?,?,?,?,?)'
        );
        $insert->execute([$userId, $fields['name'], $fields['description'], $fields['is_favorite'], $legacyId]);
        $collectionId = (int)$pdo->lastInsertId();
        $created++;
      } else {
        $collectionId = (int)$collectionId;
      }

      $memoryReferences = $item['memory_ids'] ?? [];
      if (!is_array($memoryReferences) || count($memoryReferences) > 500) {
        throw new DomainException('Koleksiyon anı listesi geçersiz.', 422);
      }
      foreach ($memoryReferences as $reference) {
        if (!is_string($reference) && !is_int($reference)) continue;
        $memoryId = ben_collection_owned_memory_id($pdo, $userId, (string)$reference);
        if ($memoryId === null) continue;
        $link = $pdo->prepare(
          'INSERT OR IGNORE INTO memory_collection_items(collection_id,memory_id) VALUES(?,?)'
        );
        $link->execute([$collectionId, $memoryId]);
        $membershipsAdded += $link->rowCount() > 0 ? 1 : 0;
      }
    }
    if ($startedTransaction) $pdo->commit();
  } catch (Throwable $error) {
    if ($startedTransaction && $pdo->inTransaction()) $pdo->rollBack();
    throw $error;
  }
  return [
    'collections_created' => $created,
    'memberships_added' => $membershipsAdded,
  ];
}

function ben_collection_list_memories(PDO $pdo, int $userId, int $collectionId, int $limit = 100, int $beforeId = 0): array {
  if (!ben_collection_fetch($pdo, $userId, $collectionId)) {
    throw new DomainException('Koleksiyon bulunamadı.', 404);
  }
  $limit = max(1, min(100, $limit));
  $sql = "SELECT m.*, u.username AS username, u.avatar_url AS avatar_url,
                 (SELECT COUNT(*) FROM memory_likes l WHERE l.memory_id=m.id) AS likes_count,
                 (SELECT COUNT(*) FROM memory_saves s WHERE s.memory_id=m.id) AS saves_count,
                 (SELECT COUNT(*) FROM comments c WHERE c.memory_id=m.id) AS comments_count,
                 EXISTS(SELECT 1 FROM memory_likes l WHERE l.memory_id=m.id AND l.user_id=?) AS liked,
                 EXISTS(SELECT 1 FROM memory_saves s WHERE s.memory_id=m.id AND s.user_id=?) AS saved
          FROM memory_collection_items i
          JOIN memories m ON m.id=i.memory_id
          LEFT JOIN users u ON u.id=m.user_id
          WHERE i.collection_id=? AND m.user_id=? AND m.entry_format='post'
            AND (m.expires_at IS NULL OR m.expires_at>CURRENT_TIMESTAMP)";
  $params = [$userId, $userId, $collectionId, $userId];
  if ($beforeId > 0) {
    $sql .= ' AND m.id < ?';
    $params[] = $beforeId;
  }
  $sql .= ' ORDER BY m.id DESC LIMIT ' . $limit;
  $statement = $pdo->prepare($sql);
  $statement->execute($params);
  return $statement->fetchAll(PDO::FETCH_ASSOC);
}

function ben_dispatch_collection_routes(PDO $pdo, string $path, string $method, array $input, array $query): void {
  if ($path !== 'collections' && !str_starts_with($path, 'collections/')) return;
  $userId = ben_require_user_id($pdo);

  try {
    if ($path === 'collections' && $method === 'GET') {
      echo json_encode(ben_collection_list($pdo, $userId), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
      exit;
    }
    if ($path === 'collections' && $method === 'POST') {
      echo json_encode(['ok' => true, 'collection' => ben_collection_create($pdo, $userId, $input)], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
      exit;
    }
    if ($path === 'collections/import' && $method === 'POST') {
      $items = $input['collections'] ?? null;
      if (!is_array($items)) throw new DomainException('Koleksiyon aktarım listesi geçersiz.', 422);
      echo json_encode(['ok' => true] + ben_collection_import_legacy($pdo, $userId, $items), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
      exit;
    }
    if (preg_match('#^collections/([1-9][0-9]*)$#', $path, $match) && $method === 'POST') {
      echo json_encode(['ok' => true, 'collection' => ben_collection_update($pdo, $userId, (int)$match[1], $input)], JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
      exit;
    }
    if (preg_match('#^collections/([1-9][0-9]*)$#', $path, $match) && $method === 'DELETE') {
      ben_collection_delete($pdo, $userId, (int)$match[1]);
      echo json_encode(['ok' => true]);
      exit;
    }
    if (preg_match('#^collections/([1-9][0-9]*)/memories$#', $path, $match) && $method === 'POST') {
      $reference = trim((string)($input['memory_id'] ?? ''));
      if ($reference === '') throw new DomainException('Anı kimliği gerekli.', 422);
      ben_collection_add_memory($pdo, $userId, (int)$match[1], $reference);
      echo json_encode(['ok' => true]);
      exit;
    }
    if (preg_match('#^collections/([1-9][0-9]*)/memories/([1-9][0-9]*)$#', $path, $match) && $method === 'DELETE') {
      ben_collection_remove_memory($pdo, $userId, (int)$match[1], (int)$match[2]);
      echo json_encode(['ok' => true]);
      exit;
    }
    if (preg_match('#^collections/([1-9][0-9]*)/memories$#', $path, $match) && $method === 'GET') {
      $limit = max(1, min(100, (int)($query['limit'] ?? 50)));
      $beforeId = max(0, (int)($query['before_id'] ?? 0));
      echo json_encode(ben_collection_list_memories($pdo, $userId, (int)$match[1], $limit, $beforeId), JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
      exit;
    }
  } catch (DomainException $error) {
    $status = (int)$error->getCode();
    $status = $status >= 400 && $status <= 599 ? $status : 422;
    ben_error($error->getMessage(), $status, $status === 404 ? 'COLLECTION_NOT_FOUND' : 'INVALID_COLLECTION');
  }
}
