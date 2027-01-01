<?php
declare(strict_types=1);

require_once __DIR__ . '/../modules/identity/migrations.php';
require_once __DIR__ . '/../modules/memories/migrations.php';
require_once __DIR__ . '/../modules/social/migrations.php';
require_once __DIR__ . '/../modules/connect/migrations.php';
require_once __DIR__ . '/../modules/trust/migrations.php';
require_once __DIR__ . '/../modules/economy/migrations.php';
require_once __DIR__ . '/../modules/world/migrations.php';

function ben_schema_column_exists(PDO $pdo, string $table, string $column): bool {
  if (!preg_match('/^[a-z_][a-z0-9_]*$/i', $table) ||
      !preg_match('/^[a-z_][a-z0-9_]*$/i', $column)) {
    throw new InvalidArgumentException('Invalid schema identifier.');
  }

  $statement = $pdo->query('PRAGMA table_info("' . $table . '")');
  foreach ($statement->fetchAll(PDO::FETCH_ASSOC) as $row) {
    if ((string)($row['name'] ?? '') === $column) return true;
  }
  return false;
}

/**
 * Collect domain-owned migration statements into the historical migration
 * batches. Version IDs and statement positions are stable for deployed DBs;
 * each version still executes in one transaction in ben_migrate().
 */
function ben_schema_migrations(): array {
  $modules = [
    ben_identity_schema_migrations(),
    ben_memories_schema_migrations(),
    ben_social_schema_migrations(),
    ben_connect_schema_migrations(),
    ben_trust_schema_migrations(),
    ben_economy_schema_migrations(),
    ben_world_schema_migrations(),
  ];

  $plan = [];
  foreach ($modules as $moduleMigrations) {
    foreach ($moduleMigrations as $version => $statements) {
      if (!is_string($version) || $version === '' || !is_array($statements)) {
        throw new LogicException('Invalid module schema migration definition.');
      }
      foreach ($statements as $position => $sql) {
        if (!is_int($position) || $position < 1 || !is_string($sql) || trim($sql) === '') {
          throw new LogicException('Invalid module schema migration statement.');
        }
        if (isset($plan[$version][$position])) {
          throw new LogicException("Duplicate schema migration position: $version#$position");
        }
        $plan[$version][$position] = $sql;
      }
    }
  }

  ksort($plan, SORT_STRING);
  foreach ($plan as $version => &$statements) {
    ksort($statements, SORT_NUMERIC);
    $positions = array_keys($statements);
    if ($positions !== range(1, count($positions))) {
      throw new LogicException("Incomplete schema migration statement order: $version");
    }
    $statements = array_values($statements);
  }
  unset($statements);

  return $plan;
}

function ben_migrate(PDO $pdo): void {
  $pdo->exec('CREATE TABLE IF NOT EXISTS schema_migrations (version TEXT PRIMARY KEY, applied_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)');
  $migrations = ben_schema_migrations();

  foreach ($migrations as $version => $statements) {
    $check = $pdo->prepare('SELECT 1 FROM schema_migrations WHERE version=?');
    $check->execute([$version]);
    if ($check->fetchColumn()) continue;

    $pdo->beginTransaction();
    try {
      foreach ($statements as $sql) {
        // A previous deployment may have added a column before its migration
        // record was committed. Skip that ALTER instead of failing every API
        // request on the already-existing column.
        if (preg_match('/^ALTER TABLE ([a-z_][a-z0-9_]*) ADD COLUMN ([a-z_][a-z0-9_]*)/i', trim($sql), $columnMatch) &&
            ben_schema_column_exists($pdo, $columnMatch[1], $columnMatch[2])) {
          continue;
        }

        try {
          $pdo->exec($sql);
        } catch (Throwable $e) {
          // Legacy ALTER TABLE statements are intentionally idempotent.
          if ($version === '003_legacy_columns') continue;
          throw $e;
        }
      }
      $pdo->prepare('INSERT INTO schema_migrations(version) VALUES(?)')->execute([$version]);
      $pdo->commit();
    } catch (Throwable $e) {
      if ($pdo->inTransaction()) $pdo->rollBack();
      throw $e;
    }
  }
}
