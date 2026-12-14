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
  ];
}
