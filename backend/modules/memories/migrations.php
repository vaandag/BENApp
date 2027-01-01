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
    '026_memory_collections' => [
      1 => "CREATE TABLE IF NOT EXISTS memory_collections (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, name TEXT NOT NULL, description TEXT NULL, is_favorite INTEGER NOT NULL DEFAULT 0, legacy_id TEXT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE)",
      2 => 'CREATE UNIQUE INDEX IF NOT EXISTS idx_memory_collections_user_legacy ON memory_collections(user_id, legacy_id) WHERE legacy_id IS NOT NULL',
      3 => "CREATE TABLE IF NOT EXISTS memory_collection_items (collection_id INTEGER NOT NULL, memory_id INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(collection_id,memory_id), FOREIGN KEY(collection_id) REFERENCES memory_collections(id) ON DELETE CASCADE, FOREIGN KEY(memory_id) REFERENCES memories(id) ON DELETE CASCADE)",
      4 => 'CREATE INDEX IF NOT EXISTS idx_memory_collection_items_memory ON memory_collection_items(memory_id)',
      5 => 'CREATE INDEX IF NOT EXISTS idx_memory_collections_user_updated ON memory_collections(user_id, updated_at DESC, id DESC)',
    ],
    '028_current_world_location' => [
      1 => 'ALTER TABLE memories ADD COLUMN location_captured_at TEXT NULL',
    ],
    '030_world_map_posts_location_index' => [
      1 => "CREATE INDEX IF NOT EXISTS idx_memories_map_posts_location
            ON memories(lat, lng, id DESC)
            WHERE entry_format = 'post' AND lat IS NOT NULL AND lng IS NOT NULL",
    ],
    '035_public_collections' => [
      1 => 'ALTER TABLE memory_collections ADD COLUMN is_public INTEGER NOT NULL DEFAULT 0',
      2 => 'ALTER TABLE memory_collections ADD COLUMN share_slug TEXT NULL',
      3 => 'CREATE UNIQUE INDEX IF NOT EXISTS idx_memory_collections_share_slug ON memory_collections(share_slug) WHERE share_slug IS NOT NULL',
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
