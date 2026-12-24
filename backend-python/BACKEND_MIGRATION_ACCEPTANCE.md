# BENApp PHP → Python Migration — Acceptance Ledger

Updated: 2026-12-24

This ledger is intentionally conservative. A source file, model or endpoint is not
considered production-migrated until route/payload compatibility, authorization,
privacy, database migration coverage, passing tests, staging verification and an
operational rollback procedure have all been proven.

## Present in the Python branch

- FastAPI application at the existing `/api` route root.
- Request IDs, CORS configuration and PHP-compatible JSON error envelope.
- Async SQLAlchemy database layer and ordered Alembic migrations.
- Identity: register/login/session/logout/password change, bcrypt-to-Argon2id upgrade.
- One-time hashed password recovery with 15-minute expiry, five-attempt cap and Resend mail.
- Password-confirmed account deletion and email-verified deletion request/confirmation.
- Memory feed/detail/create/edit/delete/like/save/map/map-density basics, visibility, expiry, journal isolation and fresh publish-location validation.
- Memory collections, membership, legacy import and paging.
- Social profile/search/follow, comments/replies/reactions, block/privacy and basic report flows.
- Clan create/list/detail, open/approval membership, roles, requests, messages, events, RSVP, attendance, missions, geofence contributions and privacy-aware map discovery.
- Direct messages/conversations; edit/delete/read state.
- Notifications and device registration; encrypted FCM FIDs with HTTP v1 `fid` targeting, legacy FCM token and direct APNs-token compatibility, provider dispatch queue, provider acceptance records and in-app admin announcement history/broadcast/targeted delivery.
- Live broadcasting implementation is retained for a later release, but every live/WebRTC/chat route and live-only economy endpoint is disabled by default in V1 with `410 LIVE_FEATURE_DISABLED`; activation requires the explicit `BEN_LIVE_BROADCASTING_ENABLED=true` operator flag.
- Region resolution, Nominatim place search/cache, regional rooms and regional messages.
- Private media upload, signature checks, size cap, idempotent upload key, isolated quarantine, owner/admin preview, verified promotion on approval, byte ranges and manual review.
- Optional OpenAI image prescreen and FFmpeg sampled-video prescreen; missing configuration/tooling safely falls back to manual review and never auto-approves.
- Coin transfers and wallet remain available; store purchase verification fails closed. Live gifts and creator earnings are retained but feature-gated and excluded from V1.
- V369 XP/rank/level/badge read model.
- World event proposal/moderation/RSVP/capacity/chat/edit/cancel/report, reminder records, featured places and map-ad draft/activation lifecycle.
- Python 3.12/3.13 GitHub Actions quality workflow and integration tests.

## Still blocks PHP retirement

### Identity, account and compliance
- Full user data export and retention/legal-hold policies.
- Production Resend configuration, domain verification and mail delivery monitoring.
- Session rotation/revocation parity across every older client flow.
- Abuse/threat-model testing and rate-limit parity across all identity endpoints.
- Account deletion physical cleanup against production object storage and backup-retention policy.

### Memories, media and Trust
- Full media replace/delete/ownership and legacy byte-range fixture parity.
- Automated image/video moderation provider; current review queue is manual.
- Moderation appeals/history and all admin operator workflows.
- Full report target coverage and legacy moderation response fixtures.
- Production file/object storage, virus scanning and orphan-file reconciliation.

### Social and community
- Complete clan UI payload/fixture parity for every Flutter build still in the field.
- Clan transfer-of-ownership and full admin/operator lifecycle parity.
- Comprehensive block filtering across every remaining discovery, notification and chat surface.
- Load tests for large clans, fan-out and hot conversations.

### Connect and real time
- Production WebSocket transport/pub-sub; signaling and chat still rely on HTTP polling.
- Production APNs/FCM project credentials, Firebase FID acquisition in Flutter, device installation acceptance and provider delivery/bounce monitoring. Provider acceptance is recorded; actual on-device display is not guaranteed.

### Economy and progression
- Apple App Store and Google Play signed receipt/transaction verification, refunds, revocation, reconciliation and sandbox tests.
- Audited progression triggers and anti-abuse rules; current rank view derives XP from activity counts.
- Store purchase fulfillment remains disabled; no real-money purchase is accepted by Python.

### BEN WORLD
- Production APNs/FCM credentials, registered production device tokens and provider acceptance records for World event reminders; Compose now runs the in-app reminder and remote push workers once per minute.
- Full map-ad impressions/clicks/billing, campaign analytics, self-service business onboarding and moderation.
- Featured-place edit/delete and operator data-management parity.
- Geospatial query/load/performance tests using PostgreSQL/PostGIS at realistic scale.
- External geocoder availability, rate governance, attribution and fallback acceptance.

## Intentionally deferred beyond V1

- Live broadcast creation/viewer flows, WebRTC/TURN signaling, live chat, gifts and creator earnings. Their code and historical data remain in the repository/database, but the Python API now returns `410 LIVE_FEATURE_DISABLED` by default. Do not provision TURN or activate live endpoints for V1.
- Live-only economy settlement and creator payout operations. Normal wallet, coin transfers and progression remain separate.

## Database and production cutover gates

- Current live deployment uses PHP/PDO and SQLite. Python migrations target PostgreSQL; spatial queries are intended for PostGIS.
- No production SQLite data has been copied by this branch.
- No production database credentials, backups or media directory have been used.
- A read-only SQLite inventory tool now reports schema objects, migration IDs, row counts, per-table SHA-256 checksums, SQLite integrity and foreign-key checks without exporting row values; run it against a transactionally consistent backup.
- A machine-readable import contract now enumerates all 46 PHP domain tables, the `schema_migrations` manifest-only rule, target-only Python tables and special session/media/ledger/notification handling.
- A read-only structural preflight compares a source inventory against that contract and the Python ORM, validating complete table coverage, target presence, integrity, foreign keys, row counts and checksum metadata. It never opens or writes either database and never imports records.
- A column-level schema audit now replays literal PHP `CREATE TABLE` / `ALTER TABLE` DDL in an in-memory SQLite schema and compares every source column with target ORM metadata, including field renames, type conversions and required target-only policies.
- The schema audit is complemented by a read-only value preflight, physical media signature/hash reconciliation, deterministic row transformers and a streaming transform dry-run. These checks reject ambiguous timestamps, malformed JSON, unsupported MIME/extension pairs, missing media evidence and unapproved media URLs without exporting private row values.
- A guarded one-shot PostgreSQL importer is implemented. It requires all preflight reports, an explicitly acknowledged offline SQLite backup, an empty Alembic-current PostGIS staging database and a separate empty staging media path. It uses advisory/table locks, preserves FK ordering and comment reply links, verifies copied media, synchronizes sequences, and writes a one-time audit marker.
- CI now executes both a rollback-only PostgreSQL rehearsal and a persistent import using synthetic SQLite generated from the PHP migrations. The persistent test covers users, sessions, memories, comment/reply relationships, media/avatar copies, rewritten URLs and the import audit record. This proves the implementation path against synthetic data, not the contents of the real BENApp database.
- A real transactionally consistent SQLite backup and matching copied media roots have not been supplied. Real-data migration rehearsal, per-table source/target row and checksum parity, destination backup/restore, production-like load checks and an operational rollback drill remain mandatory cutover gates.
- PostgreSQL sequence values are non-transactional. A failed database transaction can leave harmless sequence gaps; source IDs and committed table rows, not sequence continuity, define migrated data.
- Inventory every table, column, index, foreign key, migration ID and row count before export.
- Preserve numeric IDs, password hashes, sessions, privacy, notification targets, media names, financial records, clan memberships and location-linked content.
- Rehearse the import against a restorable copy; compare row counts and deterministic checksums; verify media hashes, FK integrity and spatial indexes.
- Never run both API implementations as writers against divergent production copies.
- Provision backup/restore, monitoring, secrets, Redis, object storage, mail, TURN, TLS and incident/rollback playbooks before cutover.
- Switch DNS/reverse proxy only after Flutter contract tests and staging acceptance pass. Keep PHP rollback available until its rollback window expires.

## Mobile build gates

- Flutter still uses the legacy PHP API URL.
- Do not call an IPA/APK a Python-backend build until build configuration points at a deployed Python staging API and critical flows pass.
- IPA/APK must be produced by GitHub Actions from the verified release commit and artifact existence checked.
- Real iPhone and Android install/acceptance tests remain required after the user installs the packages.

## Final release decision

**NOT READY for PHP retirement, production API switch, or final IPA/APK sign-off.**

The Python branch is a substantial migration implementation and test foundation, not
a completed production cutover. Unchecked parity and operational gates remain release
blockers, not optional polish.
