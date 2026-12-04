<?php
declare(strict_types=1);

/**
 * BEN World owns persistent geographic/regional room identity.
 */
function ben_world_schema_migrations(): array {
  return [
    '001_core' => [
      12 => "CREATE TABLE IF NOT EXISTS regional_rooms (id INTEGER PRIMARY KEY AUTOINCREMENT, slug TEXT UNIQUE NOT NULL, name TEXT NOT NULL, country TEXT NOT NULL DEFAULT 'TR', created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
    ],
  ];
}
