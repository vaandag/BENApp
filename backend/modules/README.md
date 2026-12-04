# BEN API module boundaries

The backend is a PHP modular monolith. Keep `backend/public/index.php` as the HTTP entry point and preserve every existing public route and payload while extracting domain behavior.

## Implemented backend modules

| Module | Extracted implementation | Legacy compatibility include |
|---|---|---|
| Identity | `identity/account_deletion.php` | `public/lib/account_deletion.php` |
| Memories | `memories/memory_update.php` | `public/lib/memories.php` |
| Social | `social/comments.php` | `public/lib/comments.php` |
| Connect | `connect/messaging.php`, `notifications.php`, `live_sessions.php`, `live_chat.php`, `notification_engine.php`, `admin_notifications.php` | Matching `public/lib/*.php` bridges |
| Trust | `trust/moderation.php` | `public/lib/moderation.php` |
| Media | `media/media_access.php` | `public/lib/media_access.php` |
| Economy | `economy/coins.php` | `public/lib/coins.php` |

Legacy files now act as thin `require_once` compatibility bridges. The route definitions and public URL paths have not been moved yet.

## Shared backend core

Database bootstrap, schema migrations, HTTP response helpers, bearer-session authentication and common security primitives remain shared infrastructure. They should move under `backend/core/` as a separate foundation step, still behind existing public include paths.

## Extraction guardrails

- Do not change endpoint names, HTTP methods, authorization checks or request/response payloads as part of a file move.
- The public entry point must continue loading old include paths until every route has been migrated.
- Preserve transaction boundaries, owner/privacy/block checks and rate limits.
- Keep server-side authorization authoritative; never trust client-supplied owner IDs.
- Move one domain or shared-foundation batch at a time and keep the existing PHP tests pointed at the compatibility includes.
- Do not split modules into separate deployables or databases.

See [BEN Platform Architecture](../../docs/BEN_PLATFORM_ARCHITECTURE.md).
