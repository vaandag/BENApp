# BENApp PHP → Python backend migration status

Updated: 2026-12-23

## Target architecture

- Flutter/Dart remains the iOS and Android client.
- FastAPI/Python is the target application backend. PHP remains the active production
  backend only during the migration and rollback window.
- PostgreSQL is the transactional source of truth; PostGIS handles geographic queries
  and spatial indexes.
- Redis is the target for distributed throttling, caches and realtime pub/sub.
- MapLibre remains the 3D map renderer in Flutter. The BEN design system and
  `ui/ben-design-system-v1` remain outside this backend migration.
- The public API route root remains `/api`.

## Implemented in `backend-python/`

| Area | Current implementation |
|---|---|
| API foundation | FastAPI, `/api` route root, request IDs, CORS and PHP-compatible JSON error envelope |
| Database | Async SQLAlchemy, PostgreSQL-oriented models and ordered Alembic migrations including PostGIS |
| Identity | Register/login/logout/current user, sessions, bcrypt-to-Argon2id upgrade and password change |
| Account | One-time password recovery and password-confirmed / email-confirmed account deletion |
| Memories | Feed/detail/create/edit/delete, like/save, map viewport/density, privacy, expiry and fresh publish-location checks |
| Collections | Collection CRUD, membership, legacy import and paging |
| Social and Trust | Profiles/search, follow graph, comments/replies/reactions, blocks, privacy settings and basic reports |
| Clans | Clan lifecycle, membership/roles/requests, chat, events, RSVP, missions and geofence contributions |
| Messaging | Direct conversations, messages, read state, edit and delete |
| Notifications | In-app feeds, unread/read/delete, encrypted Firebase Installation IDs (FIDs), FCM HTTP v1 `fid` targeting, legacy FCM registration-token and direct APNs-token compatibility, retrying APNs/FCM dispatch, provider-acceptance history and admin announcement delivery |
| Live | Room/peer lifecycle, HTTP WebRTC signaling queue, acknowledgements, ICE configuration and live chat |
| Media | Private upload/quarantine, signature and size checks, idempotent uploads, byte ranges and manual review |
| Media prescreen | Optional OpenAI image and FFmpeg sampled-video prescreen; results are advisory and do not auto-approve |
| Economy | Coin transfers, live gifts, idempotency, wallet and creator gross-earnings ledger |
| Progression | XP/rank/level/badge read model |
| BEN WORLD | Events, moderation, RSVP/capacity/chat/reports, featured places and map-ad draft/activation lifecycle |
| Regions | Place search, region resolution/cache, regional rooms and messages |
| Reminders | Cron-invokable, idempotent in-app World event reminder dispatcher |

A route or model being present is not the same as complete production parity. The
authoritative checklist is `BACKEND_MIGRATION_ACCEPTANCE.md`; route inventory is
`API_COMPATIBILITY.md`.

## Verification evidence

- GitHub Actions quality workflow runs Ruff and pytest on Python 3.12 and 3.13.
- GitHub Actions migration workflow applies the Alembic chain to PostgreSQL with
  PostGIS and checks ORM/migration drift.
- The latest verified revision is recorded by the current GitHub Actions run on
  the PR head. CI executes Python 3.12/3.13, Ruff/pytest, Flutter analysis/tests,
  Docker/Compose validation and the PostgreSQL/PostGIS Alembic/migration-drift check.
- Firebase project credentials and real-device push acceptance remain external
  configuration/device gates, not CI claims.

Local integration tests use isolated SQLite fixtures. They do not replace the
PostgreSQL/PostGIS integration workflow or production database acceptance.

## Remaining production blockers

### API and client parity
- Capture and compare real legacy PHP request/response fixtures for every Flutter
  API family and every still-supported client version.
- Confirm all status codes, null/empty behavior, pagination, error codes, auth
  behavior and media byte-range semantics against the old implementation.
- Complete the remaining Trust/admin/operator workflows and full moderation
  appeals/history parity.

### Notifications and realtime
- Firebase project/native app files, APNs authentication key and release entitlements,
  production FCM/APNs service configuration, and real iOS/Android notification acceptance.
  Flutter FID registration, encrypted target storage, retries and provider-acceptance
  records are implemented; provider acceptance does not prove on-device display.
- Add production WebSocket/pub-sub fanout; live signaling and chat still use HTTP
  polling.
- Provision TURN and pass two-device iOS/Android tests across separate networks.
- Validate reconnect, offline queue, backpressure and retention behavior.

### Media and operations
- Provision production object storage, virus scanning, orphan-file reconciliation
  and physical deletion/retention controls.
- Complete full moderation policy coverage and human-operator workflows.
- Provision production secrets, Redis, mail delivery/monitoring, TLS, backups,
  logging, metrics and alerting.

### Economy and BEN WORLD
- Implement Apple App Store and Google Play signed purchase verification,
  refunds/revocation, reconciliation and sandbox acceptance. Purchases currently
  fail closed.
- Confirm canonical gift pricing and implement audited XP award/level/badge rules.
- Add creator payout/settlement controls and financial audit.
- Complete ad impressions/clicks/billing, business self-service onboarding,
  analytics and featured-place operator data management.
- Run geospatial and load/performance acceptance against realistic PostGIS data.

### Data migration and cutover
- A read-only SQLite inventory CLI now reports source schema metadata, PHP migration IDs, row counts, per-table checksums, SQLite integrity and foreign-key checks against a consistent backup; it does not export records or import into PostgreSQL.
- A machine-readable SQLite-to-PostgreSQL import contract now enumerates all 46 PHP domain tables, records `schema_migrations` as manifest-only, and defines the media/session transforms, no-side-effect financial/notification rules and Python-only target tables.
- A read-only structural preflight compares the SQLite inventory against that contract and Python ORM table metadata; it checks missing/unknown tables, target coverage, integrity, foreign keys, row counts and checksum metadata without opening either database or importing records.
- A separate column audit now applies literal PHP migration DDL in an in-memory SQLite schema and compares each of the 46 source tables' columns to Python ORM columns, including declared renames, type conversions and policies for target-only columns.
- This audit does not inspect production row values or physical media. A real inventory, field-level value transforms, file hash/size verification, import rehearsal and restore/rollback proof remain blockers.
- A guarded one-shot importer now re-runs the transform dry-run, requires an empty Alembic-current PostGIS staging database, locks the staging target, copies only hash-verified media into a fresh staging media root, quarantines pending/rejected files, preserves FK dependency order and self-referential comment replies, synchronizes integer sequences (PostgreSQL sequence values are non-transactional and may leave harmless gaps after rollback), validates row counts/FKs, and records a one-time audit marker in the database transaction. It explicitly ignores `BEN_DATABASE_URL` and blocks known production-looking targets.
- GitHub Actions now runs a rollback-only PostgreSQL import rehearsal and a separate persistent import against a disposable CI PostGIS database using synthetic PHP-schema SQLite data. It verifies session hashing, parent/reply references, approved media and avatar file copies, rewritten URLs, sequence handling, and the post-import audit record. This is automated integration evidence, not a migration of real user data.
- No actual offline legacy SQLite backup or corresponding media directory copy has yet been supplied. Real row/media parity, backup restoration, production-like scale testing, and operational rollback remain cutover blockers.
- Obtain a transactionally consistent offline SQLite backup and separate media directory copies; do not use the live production files.
- Run the guarded importer against a restorable staging copy, then verify lossless per-table row/media parity.
- Verify IDs, foreign keys, deterministic checksums, privacy, sessions, financial
  ledgers, location data and media hashes.
- Prove backup restoration and rollback before changing production routing.
- Keep the PHP service and its rollback path available until the agreed window ends.

### Mobile release
- Flutter still targets the existing PHP production API.
- Do not treat an IPA/APK built before Python staging verification as a Python
  backend acceptance build.
- Build release artifacts from the verified release commit in CI, confirm artifact
  existence, then complete installation and critical-flow acceptance on real iOS
  and Android devices.

## Environment safety

- The Python migration remains on `backend/python-fastapi-foundation`.
- PR #3 targets `ui/ben-design-system-v1` and remains a draft until all acceptance
  gates pass.
- `main`, the active PHP production server, the live SQLite database, production
  media and Flutter's production API URL have not been changed by this migration.
- No production deployment, database export/import or API cutover has been performed.

## Release decision

**NOT READY** for PHP retirement, production API switch, or final IPA/APK sign-off.
The Python backend is a substantial, CI-tested migration foundation. Production
acceptance still depends on the blockers above and the complete acceptance ledger.
