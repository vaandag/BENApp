<?php
declare(strict_types=1);

/**
 * BEN Social owns follows, comments, replies and comment reactions.
 */
function ben_social_schema_migrations(): array {
  return [
    '001_core' => [
      3 => "CREATE TABLE IF NOT EXISTS comments (id INTEGER PRIMARY KEY AUTOINCREMENT, memory_id INTEGER NOT NULL, user_id INTEGER NOT NULL, body TEXT NOT NULL, updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      5 => "CREATE TABLE IF NOT EXISTS follows (follower_id INTEGER NOT NULL, following_id INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(follower_id, following_id))",
    ],
    '002_indexes' => [
      4 => 'CREATE INDEX IF NOT EXISTS idx_comments_memory_id ON comments(memory_id, id)',
    ],
    '010_comment_likes' => [
      1 => "CREATE TABLE IF NOT EXISTS comment_likes (comment_id INTEGER NOT NULL, user_id INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(comment_id,user_id))",
      2 => 'CREATE INDEX IF NOT EXISTS idx_comment_likes_user ON comment_likes(user_id, comment_id)',
    ],
    '011_comment_replies' => [
      1 => 'ALTER TABLE comments ADD COLUMN parent_comment_id INTEGER',
      2 => 'CREATE INDEX IF NOT EXISTS idx_comments_parent ON comments(parent_comment_id, id)',
    ],
    '024_clans' => [
      1 => "CREATE TABLE IF NOT EXISTS clans (id INTEGER PRIMARY KEY AUTOINCREMENT, owner_id INTEGER NOT NULL, name TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', category TEXT NOT NULL DEFAULT 'Genel', join_policy TEXT NOT NULL DEFAULT 'open' CHECK(join_policy IN ('open','approval')), status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','closed')), created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, FOREIGN KEY(owner_id) REFERENCES users(id) ON DELETE CASCADE)",
      2 => "CREATE TABLE IF NOT EXISTS clan_members (clan_id INTEGER NOT NULL, user_id INTEGER NOT NULL, role TEXT NOT NULL DEFAULT 'member' CHECK(role IN ('owner','admin','member')), status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','pending')), joined_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(clan_id,user_id), FOREIGN KEY(clan_id) REFERENCES clans(id) ON DELETE CASCADE, FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE)",
      3 => "CREATE TABLE IF NOT EXISTS clan_messages (id INTEGER PRIMARY KEY AUTOINCREMENT, clan_id INTEGER NOT NULL, user_id INTEGER NOT NULL, body TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, FOREIGN KEY(clan_id) REFERENCES clans(id) ON DELETE CASCADE, FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE)",
      4 => 'CREATE INDEX IF NOT EXISTS idx_clan_members_user_status ON clan_members(user_id,status,clan_id)',
      5 => 'CREATE INDEX IF NOT EXISTS idx_clan_members_clan_status_role ON clan_members(clan_id,status,role)',
      6 => 'CREATE INDEX IF NOT EXISTS idx_clan_messages_clan_id ON clan_messages(clan_id,id)',
      7 => 'CREATE INDEX IF NOT EXISTS idx_clans_category_status ON clans(category,status,created_at)',
    ],
    '025_clan_activities' => [
      1 => "CREATE TABLE IF NOT EXISTS clan_events (id INTEGER PRIMARY KEY AUTOINCREMENT, clan_id INTEGER NOT NULL, created_by INTEGER NOT NULL, title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', location_name TEXT NOT NULL, latitude REAL NOT NULL, longitude REAL NOT NULL, starts_at TEXT NOT NULL, ends_at TEXT NOT NULL, capacity INTEGER CHECK(capacity IS NULL OR capacity BETWEEN 2 AND 500), status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','cancelled')), created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, FOREIGN KEY(clan_id) REFERENCES clans(id) ON DELETE CASCADE, FOREIGN KEY(created_by) REFERENCES users(id) ON DELETE CASCADE)",
      2 => 'CREATE INDEX IF NOT EXISTS idx_clan_events_clan_start ON clan_events(clan_id,status,starts_at)',
      3 => "CREATE TABLE IF NOT EXISTS clan_event_attendees (event_id INTEGER NOT NULL, clan_id INTEGER NOT NULL, user_id INTEGER NOT NULL, status TEXT NOT NULL CHECK(status IN ('going','interested','attended')), joined_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(event_id,user_id), FOREIGN KEY(event_id) REFERENCES clan_events(id) ON DELETE CASCADE, FOREIGN KEY(clan_id) REFERENCES clans(id) ON DELETE CASCADE, FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE)",
      4 => 'CREATE INDEX IF NOT EXISTS idx_clan_event_attendees_clan_status ON clan_event_attendees(clan_id,status,event_id)',
      5 => "CREATE TABLE IF NOT EXISTS clan_missions (id INTEGER PRIMARY KEY AUTOINCREMENT, clan_id INTEGER NOT NULL, created_by INTEGER NOT NULL, title TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', target_count INTEGER NOT NULL CHECK(target_count BETWEEN 2 AND 500), location_name TEXT, latitude REAL, longitude REAL, ends_at TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','completed','cancelled','expired')), created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, CHECK((latitude IS NULL AND longitude IS NULL) OR (latitude IS NOT NULL AND longitude IS NOT NULL)), FOREIGN KEY(clan_id) REFERENCES clans(id) ON DELETE CASCADE, FOREIGN KEY(created_by) REFERENCES users(id) ON DELETE CASCADE)",
      6 => "CREATE TABLE IF NOT EXISTS clan_mission_contributions (mission_id INTEGER NOT NULL, clan_id INTEGER NOT NULL, user_id INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(mission_id,user_id), FOREIGN KEY(mission_id) REFERENCES clan_missions(id) ON DELETE CASCADE, FOREIGN KEY(clan_id) REFERENCES clans(id) ON DELETE CASCADE, FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE)",
      7 => 'CREATE INDEX IF NOT EXISTS idx_clan_missions_clan_status_end ON clan_missions(clan_id,status,ends_at)',
      8 => 'CREATE INDEX IF NOT EXISTS idx_clan_mission_contributions_clan ON clan_mission_contributions(clan_id,user_id)',
    ],
    '031_world_map_clan_event_spatial_index' => [
      1 => "CREATE INDEX IF NOT EXISTS idx_clan_events_map_active_location
            ON clan_events(latitude, longitude, ends_at, id)
            WHERE status = 'active' AND latitude IS NOT NULL AND longitude IS NOT NULL",
    ],
  ];
}
