<?php
declare(strict_types=1);

/**
 * BEN Trust owns account blocking and user-submitted content reports.
 */
function ben_trust_schema_migrations(): array {
  return [
    '007_safety_moderation' => [
      1 => "CREATE TABLE IF NOT EXISTS user_blocks (blocker_id INTEGER NOT NULL, blocked_id INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, PRIMARY KEY(blocker_id, blocked_id), CHECK(blocker_id <> blocked_id))",
      2 => 'CREATE INDEX IF NOT EXISTS idx_user_blocks_blocked ON user_blocks(blocked_id, blocker_id)',
      3 => "CREATE TABLE IF NOT EXISTS content_reports (id INTEGER PRIMARY KEY AUTOINCREMENT, reporter_id INTEGER NOT NULL, target_type TEXT NOT NULL, target_id INTEGER NOT NULL, reason TEXT NOT NULL, details TEXT NOT NULL DEFAULT '', status TEXT NOT NULL DEFAULT 'open', reviewed_by INTEGER, reviewed_at TEXT, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      4 => 'CREATE INDEX IF NOT EXISTS idx_content_reports_status_created ON content_reports(status, created_at DESC)',
      5 => 'CREATE INDEX IF NOT EXISTS idx_content_reports_target ON content_reports(target_type, target_id)',
    ],
    '016_privacy_settings' => [
      1 => "CREATE TABLE IF NOT EXISTS user_privacy_settings (user_id INTEGER PRIMARY KEY, searchable INTEGER NOT NULL DEFAULT 1 CHECK(searchable IN (0,1)), updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
    ],
    '029_media_moderation' => [
      1 => "CREATE TABLE IF NOT EXISTS media_moderation_assets (filename TEXT PRIMARY KEY, user_id INTEGER NOT NULL, sha256 TEXT NOT NULL, mime TEXT NOT NULL, status TEXT NOT NULL CHECK(status IN ('approved','rejected','review')), provider TEXT NOT NULL DEFAULT '', categories TEXT NOT NULL DEFAULT '[]', moderated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, reviewed_by INTEGER NULL, reviewed_at TEXT NULL)",
      2 => 'CREATE INDEX IF NOT EXISTS idx_media_moderation_user_status ON media_moderation_assets(user_id,status,moderated_at DESC)',
      3 => 'CREATE INDEX IF NOT EXISTS idx_media_moderation_user_hash ON media_moderation_assets(user_id,sha256,status)',
    ],
  ];
}
