# BENApp PHP → Python migration status

Updated: 2026-12-23

## Safety boundary

The existing PHP API under `backend/` remains active and authoritative. This Python
service is additive. No Flutter endpoint, production server, database, media directory,
or PHP route is changed by the foundation stage.

A domain is not considered migrated merely because a FastAPI router exists. It must
have equivalent request/response behavior, authorization, privacy/ownership rules,
rate limits, moderation, migration coverage, automated tests, and acceptance evidence.

## Domain parity

| Order | Existing PHP domain | Python status | Required parity evidence |
|---:|---|---|---|
| 0 | Shared HTTP/router/config | Foundation only | Request IDs, errors, CORS, rate limits, route compatibility |
| 1 | Identity and sessions | Not started | Registration, login, bearer sessions, refresh/revoke, password flows, account deletion |
| 2 | Media | Not started | MIME/signature checks, upload limits, private streaming, byte ranges, ownership |
| 3 | Memories and map | Not started | Feed/detail/create/edit/delete, current-location validation, privacy, expiry, map bounds/density |
| 4 | Social | Not started | Profiles, follows, comments/replies, reactions, blocks and search filtering |
| 5 | Connect | Not started | Conversations, messages, notifications, WebSocket delivery, WebRTC signaling, live chat |
| 6 | Trust/moderation | Not started | Reports, blocks, text moderation, admin authorization and audit history |
| 7 | Progression | Not started | XP, levels, activity counters and badges |
| 8 | Economy | Not started | Idempotent ledger, gifts, purchase verification and reconciliation |
| 9 | World | Not started | Regions, places, events, map ads, viewport queries and moderation |

## Database transition

- Current PHP implementation uses SQLite through PDO and applies ordered, idempotent
  migrations. The deployed database and its existing records must be preserved.
- Target direction is PostgreSQL + PostGIS, but schema design and conversion are not
  started in this foundation stage.
- Before any data cutover: inventory every table/index/constraint, map IDs and foreign
  keys, preserve password/session semantics, validate media references, take a backup,
  rehearse restore and migration on a copy, compare row counts and checksums, and define
  a tested rollback window.
- Never point both implementations at the same production database with incompatible
  migration behavior.

## Release gates

- [x] Separate Python service directory; PHP source remains intact.
- [x] Versioned health endpoints and environment configuration.
- [x] Automated smoke tests and dedicated CI workflow.
- [ ] Identity/session contract and parity tests.
- [ ] Domain-by-domain route parity.
- [ ] SQLite → PostgreSQL/PostGIS migration rehearsal.
- [ ] Staging deployment and security review.
- [ ] Flutter integration/regression tests against the Python API.
- [ ] Production cutover, monitoring, backup and rollback validation.
- [ ] Retire PHP only after an explicitly approved, verified cutover.
