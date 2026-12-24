# BENApp API compatibility inventory

Updated: 2026-12-24

The Flutter client uses an API root ending in `/api`. The automated
`test_php_python_route_parity.py` check extracts literal path/method branches and
regex-based dynamic path dispatchers from the legacy PHP module routers, then
compares them with the Python FastAPI OpenAPI operations. This proves route
presence and HTTP method coverage for the parsed PHP route forms; it does not
prove response-body, status-code, null/empty-field or side-effect parity.
A checked route means its current Python behavior has targeted Python tests.
It does not by itself prove every historical Flutter version or production-scale behavior.

## Identity and account
- [x] POST auth/register
- [x] POST auth/login
- [x] GET auth/me
- [x] POST auth/logout
- [x] POST account/password
- [x] POST auth/password/recovery/request (Resend required; fails closed when absent)
- [x] POST auth/password/recovery/complete (hashed one-time code, expiry, attempt cap, session revocation)
- [x] POST account/delete (password-confirmed data erasure)
- [x] POST account/deletion/request
- [x] POST account/deletion/confirm

## Memories and map
- [x] GET memories
- [x] GET memories/map
- [x] GET memories/map-density
- [x] GET memories/{id}
- [x] POST memories
- [x] POST memories/{id}/edit
- [x] DELETE memories/{id}
- [x] POST memories/{id}/like
- [x] POST memories/{id}/save
- [x] Memory collection CRUD, legacy import, membership and paging

## Media and Trust
- [x] POST uploads/avatar and uploads/media with Flutter multipart field names, relative URL response and optional idempotency key
- [x] GET media/{filename} with private authorization and byte-range support
- [x] Owner-bound approved media attachments on memories; unowned, unapproved or mismatched media is rejected
- [x] User block/unblock and blocks list
- [x] privacy/settings
- [x] Trust admin status, report queue enrichment, report resolution and supported report targets
- [x] Private quarantine, signature/size checks, admin-only preview, verified approve/reject promotion and audit timestamps
- [x] Two-stage visual-policy plus standard taxonomy moderation for images and one-frame-per-second video sampling up to 60 seconds; missing provider/tools fail closed to manual review
- [ ] Moderation appeals/history and real-device end-to-end media acceptance
## Social and community
- [x] User search/profile/profile edit
- [x] Followers/following/follow actions
- [x] Comments, replies, editing, deletion and reactions
- [x] Clans, membership requests, roles, messages, events, missions and contributions
- [x] Bilateral block checks on implemented memory, messaging, regional, live and clan-map discovery surfaces
- [ ] Full PHP-to-Python response-fixture parity across supported Flutter routes and versions, including response fields, status/error codes, null/empty values and side effects

## Connect and real time
- [x] Conversation and message list/send/read/edit/delete
- [x] Notification list/feed/unread/read/delete, encrypted Firebase Installation ID (FID) registration for FCM, legacy FCM registration-token and direct APNs-token compatibility, retrying provider dispatch and admin-only provider-acceptance history
- [x] Regional messages
- [deferred/disabled for V1] Live session, WebRTC signaling, ICE/TURN and live chat implementations are retained, but route dependencies return `410 LIVE_FEATURE_DISABLED` unless `BEN_LIVE_BROADCASTING_ENABLED=true` is explicitly configured.
- [x] Admin user search and announcement history/broadcast/targeted delivery to in-app notifications
- [ ] Production WebSocket/pub-sub fanout
- [ ] Firebase project/native app configuration, APNs credentials and release entitlements, production service credentials, real-device iOS/Android acceptance and provider bounce/operational monitoring. Firebase FID registration is wired; the backend sends FIDs via the FCM HTTP v1 `fid` target and retains `token` support for legacy clients. Provider acceptance is recorded but OS display is not yet proven.

## Economy, progression and BEN WORLD
- [x] Coin wallet, transfers and idempotent coin gifting
- [deferred/disabled for V1] Live gifts and creator earnings endpoints return `410 LIVE_FEATURE_DISABLED` by default; implementation and historical data are retained.
- [x] Purchase verification endpoint fails closed until Apple/Google receipt verification is configured
- [x] XP/rank/level/badge summary
- [x] Map ads and admin draft/activation lifecycle
- [x] Featured places and admin lifecycle
- [x] Place search, region resolution/cache and regional rooms
- [x] World events, moderation, RSVP/capacity, chat, edit/cancel and reports
- [x] Clan map events with private-clan membership filtering
- [ ] Apple App Store / Google Play signed purchase verification, refunds, revocation and reconciliation
- [x] Due in-app event reminder worker (cron-invokable, idempotent delivery)
- [x] Event reminder notifications enter the shared APNs/FCM dispatcher and record provider acceptance (mock-provider integration test); [ ] real APNs/FCM credentials and iOS/Android device display acceptance
- [ ] Ad impressions/clicks/billing, business self-service onboarding and analytics
- [ ] PostgreSQL/PostGIS load/performance acceptance at realistic scale

## Acceptance rule

Every unchecked in-scope V1 item blocks the production API switch. Explicitly deferred
items are not V1 acceptance requirements and must remain disabled until a later
release scope is approved. Every checked item still requires production PostgreSQL
migration rehearsal, Flutter fixture comparison, authorization/privacy testing,
staging verification and rollback evidence before PHP retirement. No production API
cutover is approved by this checklist alone.
