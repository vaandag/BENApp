# BEN API — V200

PHP + SQLite development backend for BENApp. V192 adds a production-oriented foundation while keeping the existing endpoint contract compatible with the current Flutter client.

## Ubuntu Server / Nginx

The production BEN API is served from the Ubuntu host's public document root through Nginx and PHP-FPM. Route virtual API paths such as `/api/health`, `/api/auth/login`, and `/api/memories/map` to the PHP front controller at `backend/public/index.php`.

The Nginx public-root location must include the equivalent of:

```nginx
try_files $uri $uri/ /index.php?$query_string;
```

Keep the existing PHP-FPM upstream/socket configuration. The exact Nginx site file and deployed path must be checked on the Ubuntu server before changing or reloading it.

Health check:

```bash
curl -i https://YOUR_API_HOST/api/health
```

Expected JSON contains `ok: true` and `version: "200"`. An application-level unmatched route returns HTTP 404 with code `ENDPOINT_NOT_FOUND`. A generic Nginx 404 indicates the request did not reach the BEN PHP front controller.

Run the endpoint reachability check from the repository root after deployment:

```bash
bash backend/tools/check_api_routes.sh https://api.bicanem.store/api
```

The script checks the health route and several protected routes without credentials. HTTP 401 on protected routes is expected and proves that the matching application route was reached; HTTP 404 is not expected.


For local Windows-only development, `start_ben_server.bat` remains available; it is not the Ubuntu production startup procedure.

## Environment
- `BEN_ALLOWED_ORIGIN` — production CORS origin; when unset, development remains `*`.
- `BEN_DEBUG=1` — returns the internal exception text for local debugging. Leave unset/0 outside local development.
- `BEN_LIVE_BROADCASTING_ENABLED=1` — explicit opt-in for live broadcast APIs in a future release. Leave unset/0 for BEN V1; live sessions, chat, ICE, live gifts and creator earnings return HTTP 410 with `LIVE_FEATURE_DISABLED`.
- `BEN_ADMIN_USER_IDS` — comma-separated positive user IDs permitted to use the moderation panel. Leave unset to disable admin access.

For local moderation testing, `start_ben_server.bat` asks for administrator user IDs. Enter the numeric ID(s) from `backend/public/data/ben.sqlite`; press Enter to keep the admin panel disabled. Production deployments must configure `BEN_ADMIN_USER_IDS` in the hosting environment and restart PHP workers.

See `ADMIN_MODERATION_DEPLOYMENT.md` for the complete setup.

## Local PHP test mode

PHP behavior tests that exercise user-content writes must explicitly opt into the local moderation bypass. In Windows PowerShell, set this only in the development shell before running the tests:

```powershell
$env:BEN_MODERATION_REQUIRED = "0"
php backend/tests/comments_test.php
php backend/tests/messaging_test.php
php backend/tests/live_chat_test.php
```

The local `start_ben_server.bat` launcher sets this development default only when the variable is not already supplied. Do not carry `BEN_MODERATION_REQUIRED=0` into production; production must set `BEN_MODERATION_REQUIRED=1` and provide an operator-reviewed `BEN_MODERATION_BLOCKED_TERMS_JSON` list. A missing or invalid production list intentionally blocks new/edit user text.

## Production notes
PHP built-in server + SQLite are still for local development/testing. Before opening BEN to real traffic, use HTTPS, a production web server, managed database, object storage/CDN, backups, rate limiting and structured logs. Direct messages remain separate; live broadcast transport is deferred beyond BEN V1.


## Deferred beyond BEN V1: live voice/video and TURN relay

The live API is disabled by default. It returns HTTP 410 (`LIVE_FEATURE_DISABLED`) unless `BEN_LIVE_BROADCASTING_ENABLED=1` is explicitly set for a future release. Keep the setting unset for BEN V1.


The live WebRTC API exposes `GET /api/live/ice-servers`. STUN discovery works without private credentials, but mobile carriers and restrictive NATs may require a TURN relay. The API creates short-lived Coturn REST credentials; the shared TURN secret must stay on the PHP host and must never be included in the Flutter app or committed to Git.

See [LIVE_TURN_SETUP.md](LIVE_TURN_SETUP.md) for the Coturn service, TLS, firewall and hosting environment configuration. A TURN service still has to be provisioned on the hosting infrastructure and the two environment variables set there before the API reports `turn_available: true`.

## Remote push notifications (FCM + APNs)\n\nThe Flutter app registers an FCM token per signed-in device. Android receives FCM notifications directly; iOS receives them through Firebase Cloud Messaging backed by the Apple Push Notification service. The PHP API stores tokens, queues notification events in an outbox and retries transient failures. Configure the Firebase client settings, server service-account credential, Apple APNs authentication key and scheduled worker before expecting real device delivery. Follow [FCM_PUSH_DEPLOYMENT.md](FCM_PUSH_DEPLOYMENT.md) for the exact setup and acceptance checklist.\n\n## Notification destinations

Inbox notifications carry an explicit destination in `target_type` and
`target_id`. Follow notifications open the actor's public profile; memory
likes open the related memory; comments, replies and comment likes open that
memory with its comment thread expanded; live gifts open the related live room.
Admin announcements use their announcement-history ID and open a full-page
announcement detail view. The app uses a full-page detail fallback for legacy
records whose destination is no longer available; notification taps do not
display a modal information popup.

The authenticated `GET /memories/{id}` route applies the same expiry, privacy,
and block visibility rules as the feed endpoint and is used to resolve memory
deep links when the memory is not already loaded in the current feed.


Before opening production traffic, run the one-time bulk migration from the backend root:

```bash
php backend/tools/migrate_session_tokens.php
```

The command processes sessions in bounded batches and can be re-run safely. Active legacy sessions are also upgraded automatically on first use.

## Password recovery email

The Identity module sends an 8-digit one-time recovery code through Resend. Codes expire after 15 minutes, allow at most five incorrect attempts and are rate-limited by both IP and email. A successful recovery updates the password and revokes all active sessions.

Configure these variables in the PHP hosting environment (never commit them):

- `BEN_RESEND_API_KEY` — Resend API key with permission to send mail.
- `BEN_MAIL_FROM` — sender address on a domain verified in Resend, for example `BEN <no-reply@example.com>`.

The API uses Resend's HTTPS email endpoint. Until both variables are configured, the recovery request returns a service-unavailable response rather than pretending an email was sent. Normal login and authenticated password changes remain available.


## Public BEN World Events

The independent public event API is separate from clan activities:

- GET /api/world/events?south=...&west=...&north=...&east=... — bounded public map discovery (max 120 items; supports antimeridian bounds).
- POST /api/world/events — authenticated event proposal; every user submission starts in pending moderation.
- GET /api/world/events/{id} — approved event detail or the organizer's own pending proposal.
- POST /api/world/events/{id}/rsvp — going, interested or cancel.
- POST /api/world/events/{id}/cancel — organizer/admin cancellation.
- GET /api/admin/world-events?status=pending — administrator review queue.
- POST /api/admin/world-events/{id}/status — administrator approval, rejection or cancellation.

Migration 032_world_events adds the public event and attendee tables without changing clan_events. Only approved, in-date items are returned by public map discovery.
