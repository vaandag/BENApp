<?php
declare(strict_types=1);

/**
 * BEN Economy owns the ledger of coin transfers and gifts.
 */
function ben_economy_schema_migrations(): array {
  return [
    '001_core' => [
      9 => "CREATE TABLE IF NOT EXISTS coin_transactions (id INTEGER PRIMARY KEY AUTOINCREMENT, from_user INTEGER, to_user INTEGER, amount INTEGER NOT NULL, type TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
    ],
  ];
}
