<?php
declare(strict_types=1);

require __DIR__ . '/../public/lib/schema.php';

$expectedVersions = [
  '001_core',
  '002_indexes',
  '003_legacy_columns',
  '004_live_realtime',
  '005_memory_client_id',
  '006_auth_rate_limits',
  '007_safety_moderation',
  '008_admin_announcement_history',
  '009_first_party_notification_engine',
  '010_comment_likes',
  '011_comment_replies',
  '012_memory_tags',
  '013_live_chat_and_notification_targets',
  '014_world_region_cache',
  '015_notification_comment_targets',
  '016_coin_idempotency',
  '016_privacy_settings',
  '017_password_recovery',
  '018_external_account_deletion',
  '018_live_gift_quantity',
  '019_creator_earnings_ledger',
  '020_coin_purchase_ledger',
  '021_world_map_ads',
  '022_text_card_style',
  '023_journal_entry_format',
  '024_clans',
  '025_clan_activities',
  '026_memory_collections',
  '027_world_featured_places',
  '028_current_world_location',
  '029_media_moderation',
  '030_world_map_posts_location_index',
  '031_world_map_clan_event_spatial_index',
  '032_world_events',
  '033_world_event_chat_reminders',
  '034_push_notification_tokens',
  '034_world_growth_features',
  '035_public_collections',
  '035_push_notification_outbox',
  '036_followed_place_memory_notifications',
];
$plan = ben_schema_migrations();
if (array_keys($plan) !== $expectedVersions) {
  throw new RuntimeException('The domain migration registry changed historical migration IDs or order.');
}
foreach ($plan as $version => $statements) {
  if ($statements === []) {
    throw new RuntimeException("Empty schema migration batch: $version");
  }
}

$pdo = new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE, PDO::ERRMODE_EXCEPTION);

ben_migrate($pdo);

// Simulate a deployment where ALTER TABLE succeeded but the migration record
// was not persisted. Running migrations again must not break API requests.
$pdo->exec("DELETE FROM schema_migrations WHERE version IN ('004_live_realtime', '005_memory_client_id')");
ben_migrate($pdo);

$checks = [
  'users table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='users'")->fetchColumn(),
  'memories table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='memories'")->fetchColumn(),
  'social comments table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='comments'")->fetchColumn(),
  'connect messages table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='messages'")->fetchColumn(),
  'world rooms table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='regional_rooms'")->fetchColumn(),
  'world region cache table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='world_region_cache'")->fetchColumn(),
  'world map ads table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='map_ad_campaigns'")->fetchColumn(),
  'world featured places table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='world_featured_places'")->fetchColumn(),
  'world featured places active bounds index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_world_featured_places_active_bounds'")->fetchColumn(),
  'world events table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='world_events'")->fetchColumn(),
  'world event attendees table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='world_event_attendees'")->fetchColumn(),
  'world event spatial index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_world_events_active_location'")->fetchColumn(),
  'world event review queue index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_world_events_review_queue'")->fetchColumn(),
  'world event attendee user index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_world_event_attendees_user'")->fetchColumn(),
  'world event chat messages table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='world_event_chat_messages'")->fetchColumn(),
  'world event chat event index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_world_event_chat_messages_event'")->fetchColumn(),
  'world event reminders table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='world_event_reminders'")->fetchColumn(),
  'world event reminder due index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_world_event_reminders_due'")->fetchColumn(),
  'world event reminder user index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_world_event_reminders_user'")->fetchColumn(),
  'saved places table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='world_place_saves'")->fetchColumn(),
  'followed places table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='world_place_follows'")->fetchColumn(),
  'followed regions table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='world_region_follows'")->fetchColumn(),
  'region visits table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='world_region_visits'")->fetchColumn(),
  'discovery task completion table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='world_discovery_task_completions'")->fetchColumn(),
  'product analytics table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='ben_product_analytics'")->fetchColumn(),
  'clans table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='clans'")->fetchColumn(),
  'clan members table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='clan_members'")->fetchColumn(),
  'clan messages table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='clan_messages'")->fetchColumn(),
  'clan message index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_clan_messages_clan_id'")->fetchColumn(),
  'clan events table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='clan_events'")->fetchColumn(),
  'clan event attendees table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='clan_event_attendees'")->fetchColumn(),
  'clan missions table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='clan_missions'")->fetchColumn(),
  'memory collections table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='memory_collections'")->fetchColumn(),
  'memory collection items table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='memory_collection_items'")->fetchColumn(),
  'memory collection legacy index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_memory_collections_user_legacy'")->fetchColumn(),
  'memory collection item index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_memory_collection_items_memory'")->fetchColumn(),
  'memory collection public flag' => ben_schema_column_exists($pdo, 'memory_collections', 'is_public'),
  'memory collection share slug' => ben_schema_column_exists($pdo, 'memory_collections', 'share_slug'),
  'clan mission contributions table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='clan_mission_contributions'")->fetchColumn(),
  'clan events index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_clan_events_clan_start'")->fetchColumn(),
  'world map clan event spatial index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_clan_events_map_active_location'")->fetchColumn(),
  'clan missions index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_clan_missions_clan_status_end'")->fetchColumn(),
  'economy ledger table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='coin_transactions'")->fetchColumn(),
  'trust blocks table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='user_blocks'")->fetchColumn(),
  'lives.host_peer_id' => ben_schema_column_exists($pdo, 'lives', 'host_peer_id'),
  'memories.client_id' => ben_schema_column_exists($pdo, 'memories', 'client_id'),
  'memories.text_card_style' => ben_schema_column_exists($pdo, 'memories', 'text_card_style'),
  'memories.entry_format' => ben_schema_column_exists($pdo, 'memories', 'entry_format'),
  'memories.location_captured_at' => ben_schema_column_exists($pdo, 'memories', 'location_captured_at'),
  'world map post spatial index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_memories_map_posts_location'")->fetchColumn(),
  'user_blocks table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='user_blocks'")->fetchColumn(),
  'content_reports table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='content_reports'")->fetchColumn(),
  'media moderation assets table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='media_moderation_assets'")->fetchColumn(),
  'media moderation lookup index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_media_moderation_user_status'")->fetchColumn(),
  'media moderation fingerprint index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_media_moderation_user_hash'")->fetchColumn(),
  'live chat table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='live_chat_messages'")->fetchColumn(),
  'live gifts table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='live_gifts'")->fetchColumn(),
  'notification target column' => ben_schema_column_exists($pdo, 'notifications', 'target_type'),
  'notification actor column' => ben_schema_column_exists($pdo, 'notifications', 'actor_user_id'),
  'notification comment target column' => ben_schema_column_exists($pdo, 'notifications', 'target_comment_id'),
  'followed-place notification idempotency index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_notifications_unique_place_memory'")->fetchColumn(),
  'Trust privacy settings table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='user_privacy_settings'")->fetchColumn(),
  'password recovery codes table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='password_recovery_codes'")->fetchColumn(),
  'external account deletion codes table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='account_deletion_codes'")->fetchColumn(),
  'external account deletion expiry index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_account_deletion_codes_expiry'")->fetchColumn(),
  'password recovery expiry index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_password_recovery_expiry'")->fetchColumn(),
  'coin transaction idempotency column' => ben_schema_column_exists($pdo, 'coin_transactions', 'idempotency_key'),
  'live gift idempotency column' => ben_schema_column_exists($pdo, 'live_gifts', 'idempotency_key'),
  'live gift quantity column' => ben_schema_column_exists($pdo, 'live_gifts', 'quantity'),
  'creator earnings ledger table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='creator_earnings_ledger'")->fetchColumn(),
  'creator earnings account index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_creator_earnings_creator_created'")->fetchColumn(),
  'coin purchases table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='coin_purchases'")->fetchColumn(),
  'coin purchase transaction uniqueness' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_coin_purchases_store_transaction'")->fetchColumn(),
  'coin purchase token uniqueness' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_coin_purchases_store_token_hash'")->fetchColumn(),
  'coin ledger table' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='table' AND name='coin_ledger'")->fetchColumn(),
  'coin ledger idempotency uniqueness' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='sqlite_autoindex_coin_ledger_1'")->fetchColumn(),
  'coin transaction idempotency index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_coin_transactions_sender_request'")->fetchColumn(),
  'live gift idempotency index' => (bool)$pdo->query("SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_live_gifts_sender_request'")->fetchColumn(),
];
foreach ($checks as $name => $exists) {
  if (!$exists) {
    throw new RuntimeException("Expected schema column missing: $name");
  }
}

$appliedVersions = $pdo->query('SELECT version FROM schema_migrations ORDER BY version')->fetchAll(PDO::FETCH_COLUMN);
if ($appliedVersions !== $expectedVersions) {
  throw new RuntimeException('Not all historical schema migration versions were applied.');
}

echo "Domain schema migrations preserve historical IDs, append new IDs and keep idempotent ALTER behavior.\n";
