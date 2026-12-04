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
  ];
}
