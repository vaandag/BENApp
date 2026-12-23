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
- Direct messages, notification feed and admin announcement history/delivery.
- Live room/peer lifecycle, HTTP WebRTC signaling, ICE configuration and live chat.
- Media quarantine, signature/size checks, private storage/streaming, byte ranges, advisory OpenAI image prescreen, FFmpeg sampled-video prescreen and mandatory manual publication approval.
- Coin transfers, V369 live-gift/creator ledgers, wallet and fail-closed store-purchase endpoint.
- XP/rank/levels/badges, regional rooms/chat, World events, due in-app reminder worker, featured places and sponsored map ads.

The current integration-test suite exercises these modules using isolated SQLite
fixtures. GitHub Actions runs Ruff and pytest on Python 3.12 and 3.13.

## Known release blockers

- PostgreSQL/PostGIS deployment, production migration rehearsal and rollback.
- Redis-backed distributed throttling and realtime pub/sub; current live signaling uses HTTP polling.
- Production TURN service and cross-network, two-device WebRTC acceptance.
- APNs/FCM remote push delivery; admin announcements currently create in-app notifications.
- Automated image/video moderation, appeals/history and full media lifecycle parity.
- Apple/Google signed purchase verification, refunds/revocation and financial reconciliation.
- Scheduled dispatch of World event reminders and full map-ad analytics/billing.
- Flutter legacy API fixture coverage, staging verification and real device testing.
- Production secrets, object storage, backups, monitoring and operations playbook.

See `API_COMPATIBILITY.md` and `BACKEND_MIGRATION_ACCEPTANCE.md` for the
route inventory and explicit release gates.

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

Copy `.env.example` to `.env`, optionally set `BEN_MEDIA_MODERATION_API_KEY` for advisory image/video prescreen (missing keys/tools fall back to manual review), configure a local PostgreSQL/PostGIS database,
and then run:

    alembic upgrade head
    uvicorn app.main:app --reload --host 127.0.0.1 --port 8001

The local login route is `http://127.0.0.1:8001/api/auth/login`.
The development service is not connected to production and does not migrate
the live SQLite database.

## Scheduled World event reminders

The in-app reminder dispatcher is a separate cron-invokable process. Configure the
same production database URL and run it once per minute after the database is
migrated:

    cd backend-python
    .venv/bin/python scripts/dispatch_world_event_reminders.py

The worker claims due rows with `FOR UPDATE SKIP LOCKED`, creates the in-app
notification and marks the reminder delivered in the same transaction. It does
not send APNs/FCM push notifications; remote delivery needs its own configured
provider integration and device acceptance tests.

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
