# BENApp PHP to Python migration status

Updated: 2026-12-23

## Target architecture

- Flutter/Dart remains the iOS and Android client.
- Python/FastAPI is the only target application backend language.
- PostgreSQL is the transactional source of truth; PostGIS owns geographic querying
  and spatial indexes.
- Redis is used for distributed rate limits, short-lived caches, pub/sub and realtime
  coordination where those capabilities are configured.
- MapLibre remains the 3D map renderer in Flutter. Rust is not introduced until
  profiling identifies a CPU-bound component worth moving behind a stable API.
- PHP is not part of the target architecture. Existing PHP code stays read-only
  as migration evidence until cutover and rollback windows are complete.

## Implemented and testable now

| Component | Status |
|---|---|
| FastAPI application and /api root | Implemented |
| Request ID middleware and PHP-compatible error envelope | Implemented |
| Liveness and database readiness checks | Implemented |
| Async SQLAlchemy PostgreSQL connection | Implemented |
| Alembic baseline with PostGIS extension | Implemented |
| User table and session table | Implemented |
| Argon2id password creation | Implemented |
| Legacy PHP bcrypt password verification | Implemented |
| Registration, login, current-user and logout | Implemented |
| Password change and current-session retention | Implemented |
| Identity and health smoke tests | Implemented; current CI run must pass |
| Real production PostgreSQL/PostGIS database | Not provisioned by repository changes |
| Redis production service | Not provisioned |
| Production API routing/deployment | Not changed |

## Required PHP route parity

The current PHP route dispatchers expose considerably more than login and feed.
The following domains are release blockers until their Python equivalents are
implemented and tested against the old request/response contract.

| Domain | Representative route families | Python status |
|---|---|---|
| Identity | auth/register, auth/login, auth/me, auth/logout, auth/password/recovery/*, account/password, account/delete, account/deletion/* | Partial: register/login/me/logout/password change |
| Memories | memories, memories/{id}, memories/{id}/edit, memories/{id}/like, memories/{id}/save, memories/map, memories/map-density, collections | Not started |
| Media | uploads/avatar, uploads/media, media/{filename}, admin/media-moderation/* | Not started |
| Social | users, users/{id}, users/profile, users/followers, users/following, follow, comments, comment likes/edit/delete, clans and clan activities | Not started |
| Connect | messages, conversations, message read/edit/delete, notifications/feed/read/unread/devices, live sessions, peers, signaling, ICE, live chat, regional messages, admin announcements | Not started |
| Trust | block/unblock, blocks, privacy/settings, reports, admin reports and media moderation | Not started |
| Progression | XP, activity counters, levels and badges | Not started |
| Economy | coins/gift, live/gifts/catalog, live/{id}/gift, coins/wallet, products/purchase verification, creator earnings | Not started |
| World | map/ads, admin/map-ads, featured places, place search, regions/resolve, regional rooms, public events, RSVP, event chat and reports | Not started |

The authoritative method, validation, response and authorization rules remain in
backend/modules/*/routes.php, the domain services and the existing PHP tests.
Do not mark a route migrated just because it returns a response.

## Data and security gates

- Inventory all SQLite tables, indexes, constraints, migration IDs and table row counts.
- Map all columns and numeric IDs before writing the importer.
- Preserve bcrypt hashes; verify them in Python and upgrade to Argon2id on login.
- Preserve current session behavior and never export raw session tokens.
- Preserve privacy, blocking, ownership, story expiry and moderation decisions.
- Preserve media file names and access controls; verify object storage before cutover.
- Preserve money/coin transaction idempotency and immutable ledger behavior.
- Require backups, checksums, import rehearsal and tested restore before production.
- Never start two writers against the same production data during cutover.
- Keep the old API deployable for the agreed rollback window; retire it only afterward.

## Release status

The Python service is not yet a replacement and is not safe to put behind
api.bicanem.store. Flutter's production URL and the production server are unchanged.
IPA/APK artifacts produced before route parity would still exercise the legacy PHP API
and would not validate the requested migration.
