<?php
declare(strict_types=1);

/**
 * BEN Connect owns direct messaging, notifications, live sessions, signaling,
 * live chat, gifts and administrator announcements.
 */
function ben_connect_schema_migrations(): array {
  return [
    '001_core' => [
      4 => "CREATE TABLE IF NOT EXISTS messages (id INTEGER PRIMARY KEY AUTOINCREMENT, sender_id INTEGER NOT NULL, receiver_id INTEGER NOT NULL, body TEXT NOT NULL, is_read INTEGER NOT NULL DEFAULT 0, edited_at TEXT, deleted_at TEXT, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      6 => "CREATE TABLE IF NOT EXISTS notifications (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, type TEXT NOT NULL, text TEXT NOT NULL, is_read INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      7 => "CREATE TABLE IF NOT EXISTS lives (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, title TEXT NOT NULL, place TEXT, status TEXT NOT NULL DEFAULT 'live', viewers INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      13 => "CREATE TABLE IF NOT EXISTS regional_messages (id INTEGER PRIMARY KEY AUTOINCREMENT, room_id INTEGER NOT NULL, user_id INTEGER NOT NULL, body TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
    ],
    '002_indexes' => [
      5 => 'CREATE INDEX IF NOT EXISTS idx_messages_pair ON messages(sender_id, receiver_id, id)',
      6 => 'CREATE INDEX IF NOT EXISTS idx_notifications_user ON notifications(user_id, id DESC)',
      8 => 'CREATE INDEX IF NOT EXISTS idx_regional_messages_room ON regional_messages(room_id, id)',
    ],
    '004_live_realtime' => [
      1 => 'ALTER TABLE lives ADD COLUMN host_peer_id TEXT',
      2 => "CREATE TABLE IF NOT EXISTS live_peers (peer_id TEXT PRIMARY KEY, live_id INTEGER NOT NULL, user_id INTEGER NOT NULL, role TEXT NOT NULL, joined_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, last_seen_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      3 => "CREATE TABLE IF NOT EXISTS live_signals (id INTEGER PRIMARY KEY AUTOINCREMENT, live_id INTEGER NOT NULL, from_peer TEXT NOT NULL, to_peer TEXT NOT NULL, kind TEXT NOT NULL, payload TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      4 => 'CREATE INDEX IF NOT EXISTS idx_live_peers_live ON live_peers(live_id, last_seen_at)',
      5 => 'CREATE INDEX IF NOT EXISTS idx_live_peers_user ON live_peers(user_id, live_id)',
      6 => 'CREATE INDEX IF NOT EXISTS idx_live_signals_to_peer ON live_signals(live_id, to_peer, id)',
    ],
    '008_admin_announcement_history' => [
      1 => "CREATE TABLE IF NOT EXISTS admin_announcements (id INTEGER PRIMARY KEY AUTOINCREMENT, admin_user_id INTEGER NOT NULL, audience TEXT NOT NULL, target_user_id INTEGER, title TEXT NOT NULL, body TEXT NOT NULL, recipient_count INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      2 => 'CREATE INDEX IF NOT EXISTS idx_admin_announcements_created ON admin_announcements(id DESC)',
      3 => 'CREATE INDEX IF NOT EXISTS idx_admin_announcements_target ON admin_announcements(target_user_id, id DESC)',
    ],
    '009_first_party_notification_engine' => [
      1 => "CREATE TABLE IF NOT EXISTS notification_devices (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, device_id TEXT NOT NULL UNIQUE, platform TEXT NOT NULL CHECK(platform IN ('ios','android')), label TEXT NOT NULL DEFAULT '', enabled INTEGER NOT NULL DEFAULT 1, last_seen_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      2 => 'CREATE INDEX IF NOT EXISTS idx_notification_devices_user ON notification_devices(user_id, enabled)',
      3 => 'CREATE INDEX IF NOT EXISTS idx_notifications_user_cursor ON notifications(user_id, id)',
    ],
    '013_live_chat_and_notification_targets' => [
      1 => 'ALTER TABLE notifications ADD COLUMN target_type TEXT',
      2 => 'ALTER TABLE notifications ADD COLUMN target_id INTEGER',
      3 => 'ALTER TABLE notifications ADD COLUMN actor_user_id INTEGER',
      4 => "CREATE TABLE IF NOT EXISTS live_chat_messages (id INTEGER PRIMARY KEY AUTOINCREMENT, live_id INTEGER NOT NULL, user_id INTEGER NOT NULL, body TEXT NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      5 => "CREATE TABLE IF NOT EXISTS live_gifts (id INTEGER PRIMARY KEY AUTOINCREMENT, live_id INTEGER NOT NULL, sender_id INTEGER NOT NULL, receiver_id INTEGER NOT NULL, gift_key TEXT NOT NULL, amount INTEGER NOT NULL, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)",
      6 => 'CREATE INDEX IF NOT EXISTS idx_live_chat_live_id ON live_chat_messages(live_id, id DESC)',
      7 => 'CREATE INDEX IF NOT EXISTS idx_live_gifts_live_id ON live_gifts(live_id, id DESC)',
      8 => 'CREATE INDEX IF NOT EXISTS idx_notifications_target ON notifications(target_type, target_id)',
    ],
    '015_notification_comment_targets' => [
      1 => 'ALTER TABLE notifications ADD COLUMN target_comment_id INTEGER',
    ],
    '034_push_notification_tokens' => [
      1 => 'ALTER TABLE notification_devices ADD COLUMN push_token TEXT',
      2 => 'CREATE INDEX IF NOT EXISTS idx_notification_devices_push_token ON notification_devices(push_token)',
    ],
    '035_push_notification_outbox' => [
      1 => "CREATE TABLE IF NOT EXISTS notification_push_outbox (notification_id INTEGER PRIMARY KEY, status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','delivered','skipped','failed')), attempts INTEGER NOT NULL DEFAULT 0, next_attempt_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, last_error TEXT, created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, processed_at TEXT)",
      2 => 'CREATE INDEX IF NOT EXISTS idx_notification_push_outbox_due ON notification_push_outbox(status,next_attempt_at,notification_id)',
      3 => "CREATE TRIGGER IF NOT EXISTS trg_notifications_enqueue_push AFTER INSERT ON notifications WHEN EXISTS (SELECT 1 FROM notification_devices d WHERE d.user_id=NEW.user_id AND d.enabled=1 AND d.push_token IS NOT NULL AND d.push_token<>'') BEGIN INSERT OR IGNORE INTO notification_push_outbox(notification_id) VALUES(NEW.id); END",
    ],
    '036_followed_place_memory_notifications' => [
      1 => "CREATE UNIQUE INDEX IF NOT EXISTS idx_notifications_unique_place_memory ON notifications(user_id,target_id,actor_user_id) WHERE type='place_memory' AND target_type='memory'",
    ],
  ];
}
