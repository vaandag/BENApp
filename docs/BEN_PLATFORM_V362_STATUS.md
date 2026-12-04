# BEN Platform — V362 implementation status

Branch: ui/ben-design-system-v1
Commit: https://github.com/vaandag/BENApp/commit/3844c848d0ec2f75dd705fbbea65049c8586e95f
Quality Gate: https://github.com/vaandag/BENApp/actions/runs/47326393082 — passed

## V362 — Durable Economy retry state
- Added PendingLiveGiftStore under the Economy data layer.
- Pending idempotency keys are stored by account ID and live-room ID; no password or session token is persisted.
- LiveChatPanel restores pending state before presenting another gift choice.
- The same gift/request key is reused after ambiguous network errors and app restarts; different gifts cannot replace an unresolved request.
- Successful receipts and definitive business rejections clear the pending request.
- Corrupt JSON, unsupported gift keys and invalid request IDs are discarded safely.
- Added five focused tests for store recreation, account/room isolation, clearing, corrupt JSON and invalid values.

## Other completed increments in this batch
- Media protected-media resolution moved behind Media repository paths in Home, Story, World, Explore and map-detail flows.
- Connect contract now exposes named operations instead of generic GET/POST/DELETE pass-throughs.
- Trust bilateral block visibility applied to direct profiles, followers/following, notification feed/unread counts, and live discovery/viewer counts.
- Economy coin and live gifts use server-enforced idempotency keys and unique ledger/event indexes; wallet cache updates from the server-confirmed receipt.
- Identity has an authenticated password change route and Settings UI. Backend verifies current password/session and revokes other sessions transactionally.
- World geocoding has per-IP/per-account rate limits and a server-wide one-request-per-second provider guard on cache misses.

## Verification
Quality Gate #145 passed:
- PHP syntax and API router checks.
- Account deletion and password-change tests.
- Admin access/announcement/report tests.
- Coin transactions and idempotency tests.
- Comments, live chat and live session tests.
- Media access/MIME, memory updates, messaging, notifications, progression, schema migrations, social search and World region tests.
- Flutter Analyze.
- Full Flutter test suite, including the five pending-live-gift store tests.

## Still-open work
1. Matrix-based privacy/access audit across remaining endpoints before any ranking/recommendation expansion.
2. Production APNs/FCM delivery configuration and device registration lifecycle, if remote push is in release scope.
3. Production TURN relay configuration for reliable WebRTC traversal on restrictive mobile networks.
4. Email-verified account recovery requires a production mail provider and verified sending domain.
5. Physical-device validation remains with the app owner: MapLibre camera/location/pin/cluster lifecycle, media permissions and upload interruption/resume, notification deep links, moderation and wallet refresh.
6. BEN Web/desktop and broad recommendation ranking are future-client/product scope, not native Flutter completion claims.

## Product invariants
- MapLibre 3D remains the only active map surface.
- Preserve BEN | Harita | + | Mesajlar | Profil, the turquoise create action, Story/permanent-memory separation and Anı Ağacı.
- Only ui/ben-design-system-v1 is modified; main remains untouched.
- APK/IPA builds remain user-started and were not run by this work.