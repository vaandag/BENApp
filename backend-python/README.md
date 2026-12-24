# BENApp Python API

This FastAPI service is the target backend for replacing the existing PHP API.
It is maintained on a separate migration branch and is not yet a production
replacement. Flutter and the live production server remain on PHP until every
compatibility, data migration, staging and rollback gate passes.

## Compatibility contract

- Public API root: `/api`, matching the current Flutter API root.
- Request IDs and PHP-compatible `ok/message/code` error envelopes.
- Opaque bearer tokens; only SHA-256 token digests are persisted.
- Existing PHP bcrypt hashes are verified and upgraded to Argon2id after login.
- Production Flutter API configuration must not change before staging parity is proven.

## Implemented modules

- Identity, sessions, password change/recovery, and verified account deletion.
- Memories, map viewport/density, fresh-location publishing, visibility and collections.
- Profiles, follows, comments/replies/reactions, Trust blocks, privacy and reports.
- Clans, membership requests/roles, messages, events, RSVP, missions, geofence contributions and map discovery.
- Direct messages, notification feeds, encrypted Firebase Installation ID (FID) registration with FCM HTTP v1 `fid` targeting, plus legacy FCM registration-token and direct APNs-token compatibility, retrying APNs/FCM dispatch, provider-acceptance records and admin delivery history.
- Live room/peer lifecycle, HTTP WebRTC signaling, ICE configuration and live chat.
- Flutter-compatible image/video/audio uploads, optional idempotency keys, owner-bound approved media, private quarantine/streaming and byte ranges. Images and sampled video pass a two-stage visual-policy plus taxonomy check; safe media is approved, uncertain/violence media remains quarantined for admin review, explicit visual-policy violations are rejected, and audio follows the legacy non-image moderation path.
- Coin transfers, V369 live-gift/creator ledgers, wallet and fail-closed store-purchase endpoint.
- XP/rank/levels/badges, regional rooms/chat, World events, due in-app reminder worker, featured places and sponsored map ads.

The current integration-test suite exercises these modules using isolated SQLite
fixtures. GitHub Actions runs Ruff and pytest on Python 3.12 and 3.13.

## Known release blockers

- PostgreSQL/PostGIS deployment, production migration rehearsal and rollback.
- Redis-backed distributed throttling and realtime pub/sub; current live signaling uses HTTP polling.
- Production TURN service and cross-network, two-device WebRTC acceptance.
- Firebase project/native app configuration, APNs authentication key and release entitlements, production push credentials, sandbox/device notification acceptance and provider bounce monitoring.
- Moderation appeals/history and real-device acceptance of image/video/audio upload, preview, admin review and publication.
- Apple/Google signed purchase verification, refunds/revocation and financial reconciliation.
- Firebase/APNs project configuration and real-device notification acceptance; full map-ad analytics/billing.
- Flutter legacy API fixture coverage, staging verification and real device testing.
- Production secrets, object storage, backups, monitoring and operations playbook.

See `API_COMPATIBILITY.md`, `BACKEND_MIGRATION_ACCEPTANCE.md` and
`SQLITE_POSTGRES_IMPORT_MAP.md` for route contracts, release gates and the
explicit source-to-target data mapping contract.

## Requirements

Python 3.12+, PostgreSQL with PostGIS, and a deployment secret manager.
Redis is included as a target dependency but a production Redis service is not
provisioned by this repository branch.

## Windows / WSL setup

    cd backend-python
    python3.12 -m venv .venv
    source .venv/bin/activate
    python -m pip install --upgrade pip
    python -m pip install -e ".[dev]"
    python -m pytest

Copy .env.example to .env and change POSTGRES_PASSWORD. The two-stage image/video moderation requires BEN_MEDIA_MODERATION_API_KEY; missing keys/tools fail closed into the private review queue. The isolated test stack uses Docker Compose with PostGIS, Redis and the Python API on port 8001:

    docker compose -f compose.yaml up -d --build
    docker compose -f compose.yaml logs -f api

The local login route is http://127.0.0.1:8001/api/auth/login.
The Compose stack runs migrations against its own PostGIS database and stores
media in its own named volume. It does not connect to, copy, or migrate the
live PHP/SQLite database. Register a fresh test account in this isolated stack.

For a physical Android device on the same LAN, build with the computer's LAN address:

    flutter build apk --release --dart-define=BEN_API_URL=http://192.168.1.20:8001/api

For an iPhone, use the HTTPS staging route below rather than local HTTP. To test
the Python API beside the current PHP production API, start the Compose stack and
add backend-python/nginx/benapp-python-staging.location.conf inside the existing
api.bicanem.store HTTPS server block, then validate and reload Nginx. The
snippet adds /python/api/ without changing the existing PHP /api/ location.

Build the APK/IPA with:

    --dart-define=BEN_API_URL=https://api.bicanem.store/python/api

Check https://api.bicanem.store/python/api/health/live before device tests.
The Python database is intentionally separate and starts empty; production
records are not migrated by this staging stack.


## Scheduled World event reminders

The in-app reminder dispatcher is a separate cron-invokable process. Configure the
same production database URL and run it once per minute after the database is
migrated:

    cd backend-python
    .venv/bin/python scripts/dispatch_world_event_reminders.py

The worker claims due rows with `FOR UPDATE SKIP LOCKED`, creates the in-app
notification and marks the reminder delivered in the same transaction. Docker
Compose now runs it once per minute. A separate push dispatcher queues recent
notifications for registered devices, sends through APNs or FCM, records each
provider acceptance response, retries transient failures with backoff and disables invalid
tokens. Admins can inspect attempt state and provider message IDs through
`GET /api/admin/notifications/push-deliveries`; the endpoint never reveals raw or encrypted tokens. Configure the push secrets in `.env`; without provider credentials the
worker leaves delivery rows pending rather than claiming a send. Mobile FID acquisition and real device installation/display acceptance still need Firebase/APNs project
configuration and iOS/Android testing. A provider acceptance response is not a
proof that the operating system displayed the notification.

## SQLite migration preflight inventory

Before designing or running an import, create a restorable, transactionally
consistent SQLite backup. The live PHP database uses WAL mode, so do not copy
only the main `ben.sqlite` file while PHP may still be writing. Use SQLite's
online backup command from a restricted server shell:

    sqlite3 /path/to/php/backend/data/ben.sqlite \
      ".backup '/secure/copies/ben.sqlite'"

Then run the standard-library inventory against that backup:

    python scripts/sqlite_inventory.py /secure/copies/ben.sqlite \
      --output /secure/reports/ben-sqlite-inventory.json

The command opens SQLite with `mode=ro` and `PRAGMA query_only=ON`. It does not
export row contents, modify the source, create PostgreSQL records or change API
routing. The JSON report records table/column/index/trigger/foreign-key metadata,
PHP migration version IDs, row counts, deterministic per-table SHA-256 checksums,
SQLite quick-check results, foreign-key violations and AUTOINCREMENT sequence
state. Row values such as emails, password hashes, messages and memory text are
never written to the report.

The command exits non-zero when SQLite integrity or foreign-key checks fail.
Keep the report and source copy in a restricted location; do not commit either
to Git.

Validate that inventory against the version-controlled, machine-readable mapping
contract and the target Python ORM:

    python scripts/sqlite_import_preflight.py /secure/reports/ben-sqlite-inventory.json \
      --output /secure/reports/ben-sqlite-import-preflight.json

The contract enumerates the 46 PHP domain tables, the schema_migrations
manifest-only rule, media/session transformations and Python-only target tables.
The preflight checks missing or unknown source tables, target ORM table coverage,
source integrity, foreign keys, row counts and checksum metadata. It does not
open either database, export row values or import records. Its report sets
import_performed=false and rehearsal_ready=false by design: column-level
mapping, physical media/avatar verification, destination restore and rollback
are still separate acceptance gates.

Run the independent column-level schema audit as well:

    python scripts/sqlite_schema_column_audit.py \
      --output /secure/reports/ben-sqlite-column-audit.json

This audit evaluates the literal PHP CREATE TABLE and ALTER TABLE statements
in a temporary in-memory SQLite schema, then compares every source column with
the Python ORM target columns. It records explicit field renames, SQLite-to-
PostgreSQL type conversions, source-only and target-only fields, and required
fallback policies. It never opens the live SQLite database or connects to
PostgreSQL. The media table's derived upload ID, original-name fallback, physical
byte size, moderation state and avatar URL rewrite still require real-file proof.
The inventory and preflight are source-baseline tools only. A structurally valid
report is not proof of a target PostgreSQL import, ID preservation, media-file
integrity, rollback or production cutover. Those must be verified by a separate
importer rehearsal against a restorable copy before any routing change.

## Data safety

Never point PHP and Python at the same writable database. Before cutover, inventory
every production table, column, index, foreign key and migration ID. Rehearse a
lossless export/import against a restorable copy; preserve IDs, password hashes,
session digests/expiry, privacy, notifications, media references, locations,
coin transactions, live gifts, creator ledgers and clan activity. Compare row
counts and checksums, validate media hashes and foreign keys, and test restore
and rollback before changing routing.

## Quality

    ruff check app tests
    ruff format --check app tests
    python -m pytest
    alembic check

A green CI result is code-quality evidence, not production migration acceptance.


## Firebase push setup

The Flutter client uses Firebase Messaging's modern Firebase Installation ID (FID)
registration flow (`register()` plus `onRegistered`). The required Android manifest
and iOS `Info.plist` FID opt-in flags are included in this repository. FIDs are sent
to the Python API, encrypted at rest and dispatched through the FCM HTTP v1
`message.fid` target. The client refreshes the server registration at least weekly
and after sign-out/sign-in transitions. Legacy FCM registration tokens
(`message.token`) and direct APNs device tokens remain supported during migration.
Raw identifiers are never returned by the admin delivery history.

For a configured app build, add the Firebase Android `google-services.json`
and iOS `GoogleService-Info.plist` for the actual BEN Firebase project. The
Android Google Services Gradle plugin is applied only when the JSON file exists.
Add the iOS plist to the Runner target's Copy Bundle Resources (or run the
FlutterFire configuration workflow for the selected Firebase project). In
Xcode, enable Push Notifications and Background Modes (Remote notifications
and Background fetch) for the Runner target, and use a provisioning profile
with the matching APNs entitlement. Upload the APNs authentication key to the
Firebase project.

Set the Python server's push token encryption key and FCM service-account
credentials using the deployment secret manager; keep APNs private keys and
service-account JSON out of Git. The client does not request notification
permission until an authenticated user session is available. Missing Firebase
native configuration is treated as an optional integration and does not block
app startup. Provider acceptance does not confirm that iOS/Android displayed a
notification; validate delivery and tap routing on real devices.
