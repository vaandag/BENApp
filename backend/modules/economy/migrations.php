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
    '016_coin_idempotency' => [
      1 => 'ALTER TABLE coin_transactions ADD COLUMN idempotency_key TEXT',
      2 => 'CREATE UNIQUE INDEX IF NOT EXISTS idx_coin_transactions_sender_request ON coin_transactions(from_user,idempotency_key) WHERE idempotency_key IS NOT NULL',
      3 => 'ALTER TABLE live_gifts ADD COLUMN idempotency_key TEXT',
      4 => 'CREATE UNIQUE INDEX IF NOT EXISTS idx_live_gifts_sender_request ON live_gifts(sender_id,idempotency_key) WHERE idempotency_key IS NOT NULL',
    ],
    '018_live_gift_quantity' => [
      1 => 'ALTER TABLE live_gifts ADD COLUMN quantity INTEGER NOT NULL DEFAULT 1 CHECK(quantity BETWEEN 1 AND 99)',
    ],
    '019_creator_earnings_ledger' => [
      1 => "CREATE TABLE IF NOT EXISTS creator_earnings_ledger (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        live_gift_id INTEGER NOT NULL UNIQUE,
        creator_user_id INTEGER NOT NULL,
        sender_user_id INTEGER NOT NULL,
        live_id INTEGER NOT NULL,
        gift_key TEXT NOT NULL,
        quantity INTEGER NOT NULL CHECK(quantity BETWEEN 1 AND 99),
        gross_coin_amount INTEGER NOT NULL CHECK(gross_coin_amount > 0),
        status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','settled','reversed','legacy')),
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      )",
      2 => "INSERT OR IGNORE INTO creator_earnings_ledger(live_gift_id,creator_user_id,sender_user_id,live_id,gift_key,quantity,gross_coin_amount,status)
        SELECT id,receiver_id,sender_id,live_id,gift_key,quantity,amount,'legacy' FROM live_gifts",
      3 => 'CREATE INDEX IF NOT EXISTS idx_creator_earnings_creator_created ON creator_earnings_ledger(creator_user_id,id DESC)',
      4 => 'CREATE INDEX IF NOT EXISTS idx_creator_earnings_live ON creator_earnings_ledger(live_id)',
    ],
    '020_coin_purchase_ledger' => [
      1 => "CREATE TABLE IF NOT EXISTS coin_purchases (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        store TEXT NOT NULL CHECK(store IN ('apple','google')),
        product_id TEXT NOT NULL,
        provider_transaction_id TEXT NOT NULL,
        purchase_token_hash TEXT NOT NULL,
        coin_amount INTEGER NOT NULL CHECK(coin_amount > 0),
        quantity INTEGER NOT NULL DEFAULT 1 CHECK(quantity BETWEEN 1 AND 100),
        status TEXT NOT NULL DEFAULT 'credited' CHECK(status IN ('credited','refunded','revoked')),
        environment TEXT,
        consumption_status TEXT NOT NULL DEFAULT 'not_required' CHECK(consumption_status IN ('not_required','pending','completed')),
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        verified_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      )",
      2 => 'CREATE UNIQUE INDEX IF NOT EXISTS idx_coin_purchases_store_transaction ON coin_purchases(store,provider_transaction_id)',
      3 => 'CREATE UNIQUE INDEX IF NOT EXISTS idx_coin_purchases_store_token_hash ON coin_purchases(store,purchase_token_hash)',
      4 => 'CREATE INDEX IF NOT EXISTS idx_coin_purchases_user_created ON coin_purchases(user_id,id DESC)',
      5 => "CREATE TABLE IF NOT EXISTS coin_ledger (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        amount INTEGER NOT NULL CHECK(amount <> 0),
        entry_type TEXT NOT NULL CHECK(entry_type IN ('purchase','refund','adjustment')),
        reference_type TEXT NOT NULL,
        reference_id INTEGER NOT NULL,
        idempotency_key TEXT NOT NULL UNIQUE,
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      )",
      6 => 'CREATE INDEX IF NOT EXISTS idx_coin_ledger_user_created ON coin_ledger(user_id,id DESC)',
    ],
  ];
}
