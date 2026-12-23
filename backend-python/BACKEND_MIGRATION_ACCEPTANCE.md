# BENApp PHP → Python Migration — Acceptance Ledger

Updated: 2026-12-23

This ledger is intentionally conservative. A source file, model or endpoint is not
considered production-migrated until it has exact route/payload compatibility,
authorization and privacy checks, database migration coverage, passing automated
tests, staging verification and an operational rollback procedure.

## Present in the Python branch

- FastAPI application at the existing `/api` route root.
- Shared request IDs and PHP-compatible JSON error envelope.
- Async SQLAlchemy database layer and Alembic migration chain.
- Identity basics: registration, login, session lookup/logout, password change.
- Bcrypt verification for legacy PHP password hashes and Argon2id for new hashes.
- Memory create/edit/delete/detail/feed/map/viewport-density basics.
- Fresh-location gate for new world memories and event proposals.
- Public/followers/private memory visibility, expiry, journal isolation, follow and block filtering.
- Social profile/search/follow, comments/replies/reactions, privacy search setting and basic reports.
- Direct messages and conversations; edit/delete/read state.
- Notification feed, unread count, read/delete and device registration.
- Live room/peer lifecycle, HTTP WebRTC signal queue/acknowledgement, ICE configuration and live chat.
- Private media upload, signature checks, size cap, idempotent upload key, private streaming, byte ranges and manual moderation queue.
- Coin ledger, live-gift ledger, creator earning ledger, admin gift catalogue and fail-closed purchase verification endpoint.
- XP ledger/badge read models.
- World event proposal/approval/RSVP/chat/report basics, featured-place read/search/create, map-ad draft/activation and sponsored labels.
- Python 3.12/3.13 CI workflow plus integration-test suites.

## Still blocks PHP retirement

### Identity, account and compliance
- Password recovery email parity and production Resend validation.
- Account deletion request/confirmation and complete erasure/export workflows.
- Session rotation/revocation parity under all legacy flows.
- Rate-limit parity and abuse testing across every identity endpoint.

### Memories, media and Trust
- Memory collections and ordering.
- Full media edit/replace/delete/ownership flow and protected byte-range parity with all old clients.
- Automated image/video moderation provider; the current Python queue is manual review only.
- Full moderation appeals/history, admin queue parity and operator workflows.
- Full report targets, including live, clan and world-event records.

### Social and community
- Clan CRUD, membership, roles, messages, events, missions and contributions.
- Exact profile, search, comments, notifications and legacy response-fixture parity.
- Full block filtering in every World/community/chat notification surface.

### Connect and real-time
- Production WebSocket transport/pub-sub; current live signaling and chat are HTTP polling.
- Live gifts are separate ledger operations and not yet wired into every chat response/notification contract.
- WebRTC TURN infrastructure, credentials and two-device acceptance across separate mobile/Wi-Fi networks.
- Admin announcements/history/delivery parity.
- Push delivery via APNs/FCM. Device registration alone does not prove remote notification delivery.

### Economy and progression
- Apple App Store and Google Play signed transaction verification, refund/revocation and reconciliation.
- Full coin purchase, wallet/ledger and creator settlement parity.
- Audited XP award rules, level thresholds, badge catalogue, progression event triggers and idempotency.
- Production creator/platform split policy and payout controls.

### BEN WORLD
- Region resolution/cache and regional-room membership/chat.
- Full event reminder dispatch, organizer/admin workflows and event cancellation parity.
- Full map-ad analytics, impressions/clicks, billing, self-service business onboarding and moderation.
- Featured-place edit/delete and operational data management.
- Geospatial query/load/performance tests using PostgreSQL/PostGIS at realistic scale.

## Database and production cutover gates

- The live deployment currently uses PHP/PDO and SQLite. The Python migration chain targets PostgreSQL/PostGIS.
- No production SQLite data has been copied by this branch.
- No production DB credentials, backups or media directory have been used.
- The importer must inventory every table, column, index, foreign key, migration ID and row count; preserve numeric IDs, password hashes, session expiry/digests, privacy, notification destinations, media names and immutable financial ledgers.
- The full import must be rehearsed against a restorable copy; compare row counts and deterministic checksums; verify media hashes and foreign-key integrity.
- Never run both API implementations as writers against divergent copies of production data.
- Configure backup, restore, monitoring, secrets, Redis, object storage, email, TURN and TLS before cutover.
- Switch DNS/reverse proxy only after Flutter integration tests and staging acceptance pass. Keep PHP rollback available until the rollback window expires.

## Mobile build gates

- The Flutter client currently points at the legacy PHP API root.
- Do not describe an IPA/APK as a Python-backend build until the build configuration points at the deployed Python API and critical flows pass.
- SideStore IPA and installable Android APK must be produced by GitHub Actions from the verified release commit and their artifacts checked for existence.
- Real iPhone and Android acceptance tests remain required after the user installs those artifacts.

## Final release decision

**NOT READY for PHP retirement, production API switch, or final IPA/APK sign-off.**

The Python branch is a substantial migration foundation, not a completed drop-in replacement. Unchecked parity and operational gates above are release blockers, not optional polish.
