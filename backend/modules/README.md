# BEN API module boundaries

The backend is a PHP modular monolith. \`backend/public/index.php\` remains the public HTTP entry point, but domain routing, schema definitions and operations are delegated to \`backend/modules/\` and shared core services.

Existing URL paths, HTTP methods, authorization, rate limits and response shapes are preserved. Legacy \`backend/public/lib/*.php\` files remain small \`require_once\` compatibility bridges so the entry point and existing tests can load the original include paths.

## Implemented modules

| Module | Implementation | Route dispatcher | Schema ownership |
|---|---|---|---|
| Identity | \`identity/account_deletion.php\` | \`identity/routes.php\` — registration, login, session lookup/logout, account deletion | \`identity/migrations.php\` — users, sessions, authentication rate limits |
| Memories | \`memories/memory_update.php\` | \`memories/routes.php\` — feed, detail, create, edit, delete, like/save | \`memories/migrations.php\` — memory records, metadata, media references, likes and saves |
| Social | \`social/comments.php\`, \`social/search.php\` | \`social/routes.php\` — profile/user search with bilateral-block filtering and rate limits, follows, comments/replies and comment reactions | \`social/migrations.php\` — follows, comments, replies and reactions |
| Progression | \`progression/service.php\` | \`progression/routes.php\` — XP totals, activity counters, levels, progress and achievement badges | Reuses canonical domain activity tables; no duplicate progression ledger |
| Connect | \`connect/messaging.php\`, \`notifications.php\`, \`live_sessions.php\`, \`live_chat.php\`, \`notification_engine.php\`, \`admin_notifications.php\` | \`connect/routes.php\` — conversations, messages, notifications, device registration, live sessions, peer/signaling, regional chat, ICE config and admin announcements | \`connect/migrations.php\` — messages, notifications, live sessions, signaling, chat, gifts and announcements |
| Trust | \`trust/moderation.php\` | \`trust/routes.php\` — block/unblock, blocked-user list, reports, admin status and moderation | \`trust/migrations.php\` — blocks and content reports |
| Media | \`media/media_access.php\` | \`media/routes.php\` — avatar/media uploads; protected file delivery remains streamed by the public adapter | File relocation remains in \`media/migrations.php\` |
| Economy | \`economy/coins.php\` | \`economy/routes.php\` — coin gifts and live-room gifts | \`economy/migrations.php\` — coin transaction ledger |
| World | \`world/region_service.php\` | \`world/routes.php\` — cached region resolution and regional room lookup/creation | \`world/migrations.php\` — regional room identity and coordinate-bucket geocoding cache |

## Shared backend core

These implementations now live under \`backend/core/\`:

- \`http.php\`: response helpers, request IDs, MIME detection and shared HTTP bootstrap.
- \`auth.php\`: bearer-session lookup, required-user guard and rate limiting.
- \`schema.php\`: schema migration registry/runner; it composes schema definitions from domain modules without owning their table definitions.
- \`database.php\`: SQLite PDO bootstrap.
- \`api_router.php\`: API composition root; preserves domain dispatcher order.

The historical migration IDs (\`001_core\` through \`014_world_region_cache\`), statement order within each batch, transaction boundaries and idempotent legacy-column behavior remain stable. Existing deployed SQLite databases therefore continue using their already-recorded migration versions; no database reset is required.

The public include paths under \`backend/public/lib/\` and \`backend/public/db.php\` are compatibility bridges. The SQLite database remains at \`backend/data/ben.sqlite\`.

## Public adapter responsibilities

The public entry point still handles OPTIONS, health, the one-time legacy-media relocation and the protected streaming response (including byte ranges). All product API routes are dispatched through domain modules.

## Extraction guardrails

- Do not change endpoint names, HTTP methods, authorization checks or request/response payloads as part of module extraction.
- Keep public include bridges until every deployment and test path has migrated.
- Preserve transaction boundaries, owner/privacy/block checks and rate limits.
- Keep server-side authorization authoritative; never trust client-supplied owner IDs.
- Run the PHP behavior suite through the compatibility includes after the next manually started verification run.
- Do not split modules into separate deployables or databases.

Build workflows are manual-only (\`workflow_dispatch\`). Module commits do not trigger APK or IPA builds.
See [BEN Platform Architecture](../../docs/BEN_PLATFORM_ARCHITECTURE.md).
