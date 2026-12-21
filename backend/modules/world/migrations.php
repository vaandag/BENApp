<?php
declare(strict_types=1);

/**
 * BEN World owns regional identity and sponsored map placements.
 */
function ben_world_schema_migrations(): array {
  return [
    '001_core' => [
      12 => "CREATE TABLE IF NOT EXISTS regional_rooms (id INTEGER PRIMARY KEY AUTOINCREMENT, slug TEXT UNIQUE NOT NULL, name TEXT NOT NULL, country TEXT NOT NULL DEFAULT 'TR', created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
    ],
    '014_world_region_cache' => [
      1 => "CREATE TABLE IF NOT EXISTS world_region_cache (lat_bucket INTEGER NOT NULL, lng_bucket INTEGER NOT NULL, region TEXT NOT NULL, country TEXT NOT NULL DEFAULT 'TR', updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(lat_bucket, lng_bucket))",
    ],
    '021_world_map_ads' => [
      1 => "CREATE TABLE IF NOT EXISTS map_ad_campaigns (id INTEGER PRIMARY KEY AUTOINCREMENT, business_name TEXT NOT NULL, category TEXT NOT NULL, address TEXT NOT NULL, description TEXT NOT NULL, lat REAL NOT NULL, lng REAL NOT NULL, image_url TEXT NOT NULL DEFAULT '', website_url TEXT NOT NULL DEFAULT '', starts_at TEXT NOT NULL, ends_at TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','active','paused','ended')), created_by INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      2 => 'CREATE INDEX IF NOT EXISTS idx_map_ad_campaigns_active_bounds ON map_ad_campaigns(status,starts_at,ends_at,lat,lng)',
      3 => 'CREATE INDEX IF NOT EXISTS idx_map_ad_campaigns_created ON map_ad_campaigns(id DESC)',
    ],
    '027_world_featured_places' => [
      1 => "CREATE TABLE IF NOT EXISTS world_featured_places (id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, kind TEXT NOT NULL CHECK(kind IN ('featured_place','public_point','event_zone','editorial')), category TEXT NOT NULL, address TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', lat REAL NOT NULL, lng REAL NOT NULL, image_url TEXT NOT NULL DEFAULT '', action_label TEXT NOT NULL DEFAULT '', action_url TEXT NOT NULL DEFAULT '', starts_at TEXT NOT NULL, ends_at TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','active','paused','ended')), created_by INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      2 => 'CREATE INDEX IF NOT EXISTS idx_world_featured_places_active_bounds ON world_featured_places(status,starts_at,ends_at,lat,lng)',
      3 => 'CREATE INDEX IF NOT EXISTS idx_world_featured_places_created ON world_featured_places(id DESC)',
    ],
  ];
}
