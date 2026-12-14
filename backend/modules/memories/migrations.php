<?php
declare(strict_types=1);

/**
 * BEN Memories owns memory records, media metadata, reactions and saves.
 * Sparse numeric positions retain the original SQL order inside each
 * historical migration version when the core registry combines modules.
 */
function ben_memories_schema_migrations(): array {
  return [
    '001_core' => [
      2 => "CREATE TABLE IF NOT EXISTS memories (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL DEFAULT '', lat REAL, lng REAL, location_accuracy REAL, media_type TEXT NOT NULL DEFAULT 'text', privacy TEXT NOT NULL DEFAULT 'public', post_type TEXT NOT NULL DEFAULT 'memory', expires_at TEXT NULL, media_url TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      10 => "CREATE TABLE IF NOT EXISTS memory_likes (memory_id INTEGER NOT NULL, user_id INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(memory_id,user_id))",
      11 => "CREATE TABLE IF NOT EXISTS memory_saves (memory_id INTEGER NOT NULL, user_id INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(memory_id,user_id))",
    ],
    '002_indexes' => [
      1 => 'CREATE INDEX IF NOT EXISTS idx_memories_created_id ON memories(created_at DESC, id DESC)',
      2 => 'CREATE INDEX IF NOT EXISTS idx_memories_user_created ON memories(user_id, created_at DESC, id DESC)',
      3 => 'CREATE INDEX IF NOT EXISTS idx_memories_location ON memories(lat, lng)',
    ],
    '003_legacy_columns' => [
      1 => 'ALTER TABLE memories ADD COLUMN location_accuracy REAL',
      2 => "ALTER TABLE memories ADD COLUMN media_url TEXT NOT NULL DEFAULT ''",
    ],
    '005_memory_client_id' => [
      1 => 'ALTER TABLE memories ADD COLUMN client_id TEXT',
      2 => 'CREATE UNIQUE INDEX IF NOT EXISTS idx_memories_user_client_id ON memories(user_id, client_id)',
    ],
    '012_memory_tags' => [
      1 => "ALTER TABLE memories ADD COLUMN tags TEXT NOT NULL DEFAULT '[]'",
    ],
    '022_text_card_style' => [
      1 => "ALTER TABLE memories ADD COLUMN text_card_style TEXT NOT NULL DEFAULT 'paper'",
    ],
    '023_journal_entry_format' => [
      1 => "ALTER TABLE memories ADD COLUMN entry_format TEXT NOT NULL DEFAULT 'post'",
    ],
  ];
}

/**
 * Rewrite historical public upload URLs stored by older app versions into
 * the protected BEN media route. Idempotent and safe to run repeatedly.
 */
function ben_migrate_legacy_memory_media_urls(PDO $pdo): void {
  $pdo->exec("UPDATE memories SET media_url=REPLACE(media_url,'/uploads/media/','/api/media/') WHERE media_url LIKE '%/uploads/media/%'");
}
