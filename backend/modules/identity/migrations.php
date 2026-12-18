<?php
declare(strict_types=1);

/**
 * BEN Identity owns user credentials, sessions and authentication throttling
 * schema. Numeric positions preserve the historical 001/002 SQL order.
 */
function ben_identity_schema_migrations(): array {
  return [
    '001_core' => [
      1 => "CREATE TABLE IF NOT EXISTS users (id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT UNIQUE NOT NULL, email TEXT UNIQUE NOT NULL, password_hash TEXT NOT NULL, xp INTEGER NOT NULL DEFAULT 0, coins INTEGER NOT NULL DEFAULT 0, bio TEXT NOT NULL DEFAULT '', avatar_url TEXT NOT NULL DEFAULT '', bio_font TEXT NOT NULL DEFAULT 'default', bio_color INTEGER NOT NULL DEFAULT 12307199, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      8 => "CREATE TABLE IF NOT EXISTS sessions (token TEXT PRIMARY KEY, user_id INTEGER NOT NULL, expires_at TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
    ],
    '002_indexes' => [
      7 => 'CREATE INDEX IF NOT EXISTS idx_sessions_expiry ON sessions(expires_at)',
    ],
    '006_auth_rate_limits' => [
      1 => 'CREATE TABLE IF NOT EXISTS auth_rate_limits (bucket_key TEXT PRIMARY KEY, attempts INTEGER NOT NULL, reset_at INTEGER NOT NULL)',
      2 => 'CREATE INDEX IF NOT EXISTS idx_auth_rate_limits_reset ON auth_rate_limits(reset_at)',
    ],
    '017_password_recovery' => [
      1 => "CREATE TABLE IF NOT EXISTS password_recovery_codes (user_id INTEGER PRIMARY KEY, code_hash TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, expires_at TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE)",
      2 => 'CREATE INDEX IF NOT EXISTS idx_password_recovery_expiry ON password_recovery_codes(expires_at)',
    ],
    '018_external_account_deletion' => [
      1 => "CREATE TABLE IF NOT EXISTS account_deletion_codes (user_id INTEGER PRIMARY KEY, code_hash TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0, expires_at TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE)",
      2 => 'CREATE INDEX IF NOT EXISTS idx_account_deletion_codes_expiry ON account_deletion_codes(expires_at)',
    ],
  ];
}
