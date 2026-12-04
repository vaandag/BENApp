# BEN API module boundaries

The backend is a PHP modular monolith. `backend/public/index.php` remains the public HTTP entry point, but domain routing and operations are delegated to `backend/modules/` dispatchers and helpers.

Existing URL paths, HTTP methods, authorization, rate limits and response shapes are preserved. Legacy `backend/public/lib/*.php` files remain small `require_once` compatibility bridges so the entry point and existing tests can load the original include paths.

## Implemented modules

| Module | Implementation | Route dispatcher |
|---|---|---|
| Identity | `identity/account_deletion.php` | `identity/routes.php` — registration, login, session lookup/logout, account deletion |
| Memories | `memories/memory_update.php` | `memories/routes.php` — feed, detail, create, edit, delete, like/save |
| Social | `social/comments.php` | `social/routes.php` — profile/user search, follows, comments/replies, comment reactions, XP/levels/badges |
| Connect | `connect/messaging.php`, `notifications.php`, `live_sessions.php`, `live_chat.php`, `notification_engine.php`, `admin_notifications.php` | `connect/routes.php` — conversations, messages, notifications, device registration, live sessions, peer/signaling, regional chat, ICE config and admin announcements |
| Trust | `trust/moderation.php` | `trust/routes.php` — block/unblock, blocked-user list, reports, admin status and moderation |
| Media | `media/media_access.php` | `media/routes.php` — avatar/media uploads; protected file delivery remains streamed by the public adapter |
| Economy | `economy/coins.php` | `economy/routes.php` — coin gifts and live-room gifts |
| World | — | `world/routes.php` — region resolution and regional room lookup/creation |

## Shared backend core

These implementations now live under `backend/core/`:

- `http.php`: response helpers, request IDs, MIME detection and shared HTTP bootstrap.
- `auth.php`: bearer-session lookup, required-user guard and rate limiting.
- `schema.php`: database schema and migrations.
- `database.php`: SQLite PDO bootstrap.

The public include paths under `backend/public/lib/` and `backend/public/db.php` are compatibility bridges. The SQLite database remains at `backend/data/ben.sqlite`.

## Public adapter responsibilities

The public entry point still handles OPTIONS, health, the one-time legacy-media relocation and the protected streaming response (including byte ranges). All product API routes are dispatched through domain modules.

## Extraction guardrails

- Do not change endpoint names, HTTP methods, authorization checks or request/response payloads as part of module extraction.
- Keep public include bridges until every deployment and test path has migrated.
- Preserve transaction boundaries, owner/privacy/block checks and rate limits.
- Keep server-side authorization authoritative; never trust client-supplied owner IDs.
- Run the PHP behavior suite through the compatibility includes after the next manually started verification run.
- Do not split modules into separate deployables or databases.

Build workflows are manual-only (`workflow_dispatch`). Module commits do not trigger APK or IPA builds.
See [BEN Platform Architecture](../../docs/BEN_PLATFORM_ARCHITECTURE.md).
