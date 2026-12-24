# BENApp PHP/SQLite → Python/PostgreSQL Import Map

Status: design contract only — no production data has been exported or imported.

This document records the source-to-target mapping constraints discovered in the
current PHP migration modules and Python Alembic/ORM definitions. A mapping in
this file is not proof that an import has passed. Every mapping must still be
tested against an inventory created from a consistent, restorable source copy.

## Table mapping

The current PHP schema has 46 domain-owned tables across Identity, Memories,
Social, Connect, Trust, Economy and BEN WORLD. The Python target keeps the same
table names for the domain records except for media moderation, which is merged
into the new media asset model.

| PHP / SQLite source | Python / PostgreSQL target | Import rule |
|---|---|---|
| users | users | Preserve numeric IDs, username/email, password hash, XP, coins, profile fields and creation time. Python adds `updated_at`; it has no legacy source value. |
| sessions | sessions | Preserve user/expiry/creation fields; normalize token storage as described below. |
| auth_rate_limits | auth_rate_limits | Preserve active buckets and reset times; review expired buckets during rehearsal. |
| password_recovery_codes | password_recovery_codes | Preserve only unexpired, valid one-time codes; otherwise expire/delete by explicit policy. Never log code hashes. |
| account_deletion_codes | account_deletion_codes | Preserve only unexpired requests under the approved retention policy. |
| memories, memory_likes, memory_saves | same names | Preserve IDs, owners, visibility, expiry, content, location, counters/relations and timestamps. Check every legacy column and nullable/default behavior. |
| memory_collections, memory_collection_items | same names | Preserve collection IDs, owners, item ordering and membership; verify that every referenced memory exists. |
| follows, comments, comment_likes | same names | Preserve IDs and relationships; do not replay notifications or reactions as new actions. |
| clans, clan_members, clan_messages, clan_events, clan_event_attendees, clan_missions, clan_mission_contributions | same names | Preserve IDs, roles, memberships, requests/statuses, chat, event attendance and contribution totals. Verify every FK and privacy state. |
| messages, notifications, lives, live_peers, live_signals, live_chat_messages, live_gifts | same names | Preserve IDs and relationships. Do not re-send notifications, re-run gifts, or replay WebRTC signals during import. Expired transient peers/signals may be pruned only under an explicit, recorded policy. |
| regional_rooms, regional_messages, world_region_cache | same names | Preserve region identifiers, room IDs, message IDs and coordinates. Validate coordinate ranges and PostGIS spatial columns/indexes after import. |
| admin_announcements | admin_announcements | Preserve announcement history and recipient counts; do not rebroadcast old announcements. |
| notification_devices | notification_devices | Preserve device ID, user, platform, label, enabled flag and timestamps. The current PHP schema does not contain the Python encrypted FCM/APNs target fields; do not invent them. Devices register again through the Python client flow. |
| user_blocks, user_privacy_settings, content_reports | same names | Preserve block direction, privacy flags, report state, target IDs and review audit fields. |
| coin_transactions, live_gifts, creator_earnings_ledger, coin_purchases, coin_ledger | same names | Preserve every ID, amount, quantity, idempotency key, transaction reference, provider transaction ID, status and timestamp. Import as records only: never call purchase/gift/transfer endpoints or re-credit balances. |
| map_ad_campaigns, world_featured_places, world_events, world_event_attendees, world_event_chat_messages, world_event_reminders | same names | Preserve drafts/active state, campaign bounds, moderation, RSVP, chat, reminder due/delivered state and IDs. Do not dispatch reminders during the import window. |
| media_moderation_assets | media_assets | Special transformation required; see Media section. |
| schema_migrations | migration manifest only | Record PHP migration version IDs in the inventory/report. Do not copy this table into Alembic's `alembic_version` or mark target migrations as applied by source IDs. |

Python-only tables with no direct PHP table source:

- `notification_push_deliveries`: create empty. Do not enqueue historical notifications for push delivery.
- `xp_ledger` and `user_badges`: no equivalent source ledger exists in the current PHP schema. Preserve the legacy `users.xp` value; do not fabricate historical XP events or badge awards.
- `media_assets`: populated through the special media transformation above, not by a simple same-name copy.

## Identity and session handling

PHP stores new session tokens as `sha256:<hex-digest>` and upgrades legacy
plaintext session tokens on successful use. Python uses the same
`sha256:<hex-digest>` representation.

For each source `sessions.token`:

1. If it already starts with `sha256:`, validate the suffix as a 64-character
   lowercase hexadecimal digest and preserve it byte-for-byte.
2. Otherwise, hash the exact original bearer token bytes with SHA-256 and store
   `sha256:` plus the lowercase hexadecimal digest.
3. Never store or log the original plaintext token in the target or migration
   report.
4. Preserve `user_id`, `expires_at` and `created_at`; verify that the referenced
   user exists and that expired sessions are handled according to the agreed
   retention policy.

Preserve PHP `users.password_hash` values exactly. Python supports verifying
existing bcrypt hashes and upgrading them after a successful login; do not reset
passwords or re-hash an existing hash as if it were a plaintext password.

## Media transformation and file proof

The PHP media moderation table is not structurally equivalent to Python's
`media_assets`:

- PHP `filename` → Python `stored_name`, but **not by copying the value**: PHP uses `u_<user>_<hash>.<ext>` while Python accepts only a 32-character lowercase hex basename plus extension. Derive a deterministic 32-hex name from SHA-256 of the exact legacy filename, preserve the verified extension, and physically rename/copy the file into Python private storage or `.quarantine`.
- Build one `legacy filename → target stored_name` map and use it for both media database rows and every `memories.media_url`; changing only `/uploads/media/` to `/api/media/` while leaving the PHP basename is invalid.
- PHP `user_id` → Python `owner_id`.
- PHP `sha256` and `mime` → Python `sha256` and `mime_type`.
- PHP `provider` → Python `moderation_provider`.
- PHP `categories` is a JSON list of category names; Python stores a JSON
  category map. Convert only with a tested, deterministic list-to-map transform.
- PHP `moderated_at` → Python `moderation_checked_at`.
- PHP `reviewed_by` and `reviewed_at` → the same Python audit fields.
- PHP status `review` maps to Python status `pending`; `approved` and
  `rejected` retain their meaning.
- Python additionally requires `upload_id`, `original_name` and `byte_size`.
  The PHP moderation row does not store the original client filename or byte
  size. Use a deterministic, collision-safe legacy upload ID; derive byte size
  from the matching verified file. Do not pretend the stored filename was the
  user's original filename without recording that it is a fallback.

File locations are distinct:

- Approved normal media: PHP `backend/storage/media/`.
- Pending moderation media: PHP `backend/storage/media_quarantine/`.
- Legacy normal media may still exist under `backend/public/uploads/media/`;
  the PHP backend has a request-time migration for those files.
- Avatar images are separate files under `backend/public/uploads/avatars/` and
  are not represented by `media_moderation_assets`.

For every retained media object, verify the physical file, computed byte size
and SHA-256 against the source metadata before copying. Keep pending review
files in the Python private quarantine location and keep them inaccessible via
ordinary media URLs. Avatar migration needs a separate owner/filename mapping:
copy and verify the avatar, create the required Python media record, rename to a
Python-accepted private media filename, then rewrite the user's avatar URL to
the Python API path. Do not leave avatar URLs pointing to an old public PHP
upload path after cutover.

Legacy media filename and URL conversion rules:

- Stable legacy `upload_id`: derive it from the exact source filename, for example `legacy:` plus its full SHA-256 digest; do not claim the original client idempotency key is recoverable.
- `original_name`: record an explicitly labeled legacy-filename fallback because PHP does not store the original client filename in `media_moderation_assets`.
- `byte_size`: read from the verified physical file; do not estimate it from MIME or filename.
- Avatars are a separate migration path. Parse and validate the owner encoded in `u_<user-id>_...`, match it to `users.avatar_url`, compute the file SHA-256 and size, create an approved Python `media_assets` row, rename to the Python 32-hex convention, then rewrite `users.avatar_url` to `/api/media/<stored_name>`.
- Preserve all PHP source files until the import, restore, media parity and rollback rehearsals have passed.
Rows whose referenced file is missing, whose SHA-256 does not match, or whose
status/file location is ambiguous are hard reconciliation exceptions. Do not
silently discard them or manufacture file metadata.

## Type and database invariants

- Preserve every explicit numeric primary key. After import, set each PostgreSQL
  identity/serial sequence above the maximum imported ID.
- Preserve composite primary keys (for example `live_peers.peer_id`,
  `user_blocks(blocker_id, blocked_id)`, and `user_badges(user_id, badge_key)`).
- Convert SQLite integer booleans to PostgreSQL booleans explicitly.
- Normalize timestamp strings to UTC-aware timestamps. Record and reject
  unparseable or ambiguous values rather than silently substituting current time.
- Parse JSON columns according to the target model; do not double-encode JSON
  strings or convert invalid JSON to empty objects without a reconciliation log.
- Preserve nullable values; compare source/target column nullability, defaults,
  unique constraints, indexes and FK actions.
- Preserve polymorphic report/notification targets exactly, then validate that
  each target is valid or is intentionally retained as a legacy destination.
- Keep the PHP source and Python target as separate writable databases. Never
  point both applications at the same database.

## Acceptance evidence required before a real importer can run

1. A transactionally consistent SQLite backup and its read-only inventory.
2. An explicit source-to-target column transform for each table, including
   legacy/nullable/default and timestamp behavior.
3. A dry-run report listing source rows, planned inserts, skipped/expired rows,
   FK dependencies, sequence values and media exceptions.
4. A restore test of the destination before and after import.
5. Exact per-table row counts and deterministic checksums for all directly
   mapped tables, plus media file count/size/hash reconciliation.
6. Authorization/privacy checks, ledger totals, notification target checks,
   location validation and PostGIS spatial integrity checks.
7. An operational cutover and rollback rehearsal.

Until these gates pass, the importer must not be connected to the live database,
the PHP API must remain the production writer, and Flutter's production API URL
must remain unchanged.
