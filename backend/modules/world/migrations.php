<?php
declare(strict_types=1);

/**
 * BEN World owns regional identity, sponsored placements and public events.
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
    '032_world_events' => [
      1 => "CREATE TABLE IF NOT EXISTS world_events (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        organizer_id INTEGER NOT NULL,
        title TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        category TEXT NOT NULL CHECK(category IN ('concert','festival','meetup','exhibition','sports','walking','workshop','community','other')),
        location_name TEXT NOT NULL,
        latitude REAL NOT NULL CHECK(latitude BETWEEN -90 AND 90),
        longitude REAL NOT NULL CHECK(longitude BETWEEN -180 AND 180),
        starts_at TEXT NOT NULL,
        ends_at TEXT NOT NULL,
        capacity INTEGER CHECK(capacity IS NULL OR capacity BETWEEN 2 AND 100000),
        status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','active','rejected','cancelled')),
        moderation_note TEXT NOT NULL DEFAULT '',
        reviewed_by INTEGER,
        reviewed_at TEXT,
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        CHECK(ends_at > starts_at),
        FOREIGN KEY(organizer_id) REFERENCES users(id) ON DELETE CASCADE,
        FOREIGN KEY(reviewed_by) REFERENCES users(id) ON DELETE SET NULL
      )",
      2 => "CREATE TABLE IF NOT EXISTS world_event_attendees (
        event_id INTEGER NOT NULL,
        user_id INTEGER NOT NULL,
        status TEXT NOT NULL CHECK(status IN ('going','interested')),
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY(event_id,user_id),
        FOREIGN KEY(event_id) REFERENCES world_events(id) ON DELETE CASCADE,
        FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
      )",
      3 => "CREATE INDEX IF NOT EXISTS idx_world_events_active_location
        ON world_events(latitude,longitude,ends_at,starts_at,id)
        WHERE status='active'",
      4 => 'CREATE INDEX IF NOT EXISTS idx_world_events_review_queue ON world_events(status,created_at,id)',
      5 => 'CREATE INDEX IF NOT EXISTS idx_world_events_organizer ON world_events(organizer_id,created_at DESC)',
      6 => 'CREATE INDEX IF NOT EXISTS idx_world_event_attendees_user ON world_event_attendees(user_id,updated_at DESC)',
    ],
    '034_world_growth_features' => [
      1 => "CREATE TABLE IF NOT EXISTS world_place_saves (
        id INTEGER PRIMARY KEY AUTOINCREMENT,user_id INTEGER NOT NULL,place_key TEXT NOT NULL,
        name TEXT NOT NULL,display_name TEXT NOT NULL,category TEXT NOT NULL DEFAULT 'place',
        lat REAL NOT NULL,lng REAL NOT NULL,created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        UNIQUE(user_id,place_key),FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
      )",
      2 => 'CREATE INDEX IF NOT EXISTS idx_world_place_saves_user_created ON world_place_saves(user_id,created_at DESC)',
      3 => "CREATE TABLE IF NOT EXISTS world_place_follows (
        id INTEGER PRIMARY KEY AUTOINCREMENT,user_id INTEGER NOT NULL,place_key TEXT NOT NULL,
        name TEXT NOT NULL,display_name TEXT NOT NULL,category TEXT NOT NULL DEFAULT 'place',
        lat REAL NOT NULL,lng REAL NOT NULL,created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        UNIQUE(user_id,place_key),FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
      )",
      4 => 'CREATE INDEX IF NOT EXISTS idx_world_place_follows_user_created ON world_place_follows(user_id,created_at DESC)',
      5 => "CREATE TABLE IF NOT EXISTS world_region_follows (
        user_id INTEGER NOT NULL,region_key TEXT NOT NULL,region_name TEXT NOT NULL,
        country TEXT NOT NULL DEFAULT 'TR',created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY(user_id,region_key),FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
      )",
      6 => "CREATE TABLE IF NOT EXISTS world_region_visits (
        id INTEGER PRIMARY KEY AUTOINCREMENT,user_id INTEGER NOT NULL,region_key TEXT NOT NULL,
        region_name TEXT NOT NULL,country TEXT NOT NULL DEFAULT 'TR',
        last_seen_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,visit_count INTEGER NOT NULL DEFAULT 1,
        UNIQUE(user_id,region_key),FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
      )",
      7 => 'CREATE INDEX IF NOT EXISTS idx_world_region_visits_user_seen ON world_region_visits(user_id,last_seen_at DESC)',
      8 => "CREATE TABLE IF NOT EXISTS world_discovery_task_completions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,user_id INTEGER NOT NULL,task_key TEXT NOT NULL,
        task_date TEXT NOT NULL,xp_awarded INTEGER NOT NULL DEFAULT 0,
        completed_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,UNIQUE(user_id,task_key,task_date),
        FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
      )",
      9 => 'CREATE INDEX IF NOT EXISTS idx_world_discovery_tasks_user_date ON world_discovery_task_completions(user_id,task_date DESC)',
      10 => "CREATE TABLE IF NOT EXISTS ben_product_analytics (
        id INTEGER PRIMARY KEY AUTOINCREMENT,user_id INTEGER NULL,event_name TEXT NOT NULL,
        session_id TEXT NULL,platform TEXT NOT NULL DEFAULT 'unknown',properties_json TEXT NOT NULL DEFAULT '{}',
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      )",
      11 => 'CREATE INDEX IF NOT EXISTS idx_ben_product_analytics_date_event ON ben_product_analytics(created_at,event_name)',
      12 => 'CREATE INDEX IF NOT EXISTS idx_ben_product_analytics_user_date ON ben_product_analytics(user_id,created_at)',
    ],
    '033_world_event_chat_reminders' => [
      1 => "CREATE TABLE IF NOT EXISTS world_event_chat_messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        event_id INTEGER NOT NULL,
        user_id INTEGER NOT NULL,
        body TEXT NOT NULL,
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY(event_id) REFERENCES world_events(id) ON DELETE CASCADE,
        FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
      )",
      2 => 'CREATE INDEX IF NOT EXISTS idx_world_event_chat_messages_event ON world_event_chat_messages(event_id,id DESC)',
      3 => "CREATE TABLE IF NOT EXISTS world_event_reminders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        event_id INTEGER NOT NULL,
        user_id INTEGER NOT NULL,
        reminder_type TEXT NOT NULL CHECK(reminder_type IN ('24h','1h')),
        due_at TEXT NOT NULL,
        delivered_at TEXT,
        created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        UNIQUE(event_id,user_id,reminder_type),
        FOREIGN KEY(event_id) REFERENCES world_events(id) ON DELETE CASCADE,
        FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE
      )",
      4 => 'CREATE INDEX IF NOT EXISTS idx_world_event_reminders_due ON world_event_reminders(delivered_at,due_at,id)',
      5 => 'CREATE INDEX IF NOT EXISTS idx_world_event_reminders_user ON world_event_reminders(user_id,event_id,delivered_at)',
    ],
  ];
}
