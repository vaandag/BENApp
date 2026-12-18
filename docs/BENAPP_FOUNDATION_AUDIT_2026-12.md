# BENApp Foundation Audit — 18 December 2026

Branch: `ui/ben-design-system-v1`  
Verified commit: `9fc388dbbfb98fc8d08049d4f2335d29b56f3aab`  
Quality Gate: [50371704776](https://github.com/vaandag/BENApp/actions/runs/50371704776) — passed

## Scope

This is a code and workflow audit of the app's main foundation: session/auth, API boundary, local and remote memories, feed, map, messaging, live sessions, clans, trust/safety, progression/economy, media, backend routes and automated tests. Passing CI confirms the checked code and tests run; it does not prove production credentials, store configuration, deployment services or real-device behavior are configured.

## Implemented in the codebase

- **Composition and API:** one application dependency graph; a shared API boundary; secure token-store migration from legacy preferences; bearer token state is now isolated per API-client instance.
- **Session and identity:** login/register, restore, logout, password change and recovery, account deletion and cached profile identity.
- **Memories:** server repository, local persistence with backup/atomic writes, account-scoped pending-sync IDs, idempotent media upload and retry-safe pending publication.
- **Feed:** discover/following feeds, Story versus permanent-memory metadata, pagination, media-specific cards, reactions and notification deep links.
- **Journal:** private long-form entries are represented separately from public feed memories and filtered by owner.
- **Collections:** account-scoped cloud collections, server-verified memory membership, opt-in legacy import and Flutter detail/add/remove flows; backend and Flutter regression tests are included in the quality gate.
- **Progression:** XP, level, activity counters, XP breakdown and badges use a dedicated typed Flutter repository matching the backend Progression module; the existing /rank path is unchanged.
- **Map:** the primary shell uses the 3D MapLibre map; viewport discovery, density/cluster support, world places/regions and map-ad data are implemented. The main 3D map was not replaced by the legacy 2D screen.
- **Messages and notifications:** API-backed inbox, people search, conversations, read state and destination-aware in-app notifications.
- **Live:** session creation/listing, WebRTC peer signaling, ICE configuration, heartbeat, reconnect/recovery and live chat are implemented in the codebase.
- **Community and trust:** clans/community operations, membership/activities, user blocking, reporting, moderation and profile privacy endpoints are present.
- **Progression and economy:** XP/progression and gift/coin/creator-earnings flows have app and backend code.
- **Brand/navigation:** turquoise BEN system, transparent in-app mark, separate opaque launcher asset, unchanged turquoise startup overlay, and the five-item navigation `BEN | Harita | + | Mesajlar | Profil`.

## Corrections made during this audit

1. **API token isolation:** removed the process-wide static token. Each `ApiClient` instance now owns its bearer token. Added a regression test proving two clients cannot overwrite or clear each other's token.
2. **Offline account privacy:** local memory storage is device-wide, so offline feed fallback now filters strictly to memories owned by the active account. Ownerless legacy records, other accounts' records, private journal entries and expired Stories are excluded.
3. **Personal map privacy:** profile memory/pin lists now use the same strict owner rule. Ownerless legacy records are not silently adopted by whichever account signs in.
4. **Live discovery freshness:** the live list now refreshes quietly while the app is foregrounded, pauses polling in the background, resumes with a refresh, and preserves an already visible list during a transient refresh failure.
5. Automated regression tests cover token isolation, offline memory ownership/expiry and live-list foreground/background polling.

## Remaining completion work

### P0 — production and delivery gates

- **Native push delivery is not implemented yet.** The backend notification registry stores app-installation/device metadata and in-app notification cursors; it explicitly does not send APNs/FCM pushes or wake a suspended app. Add the native APNs/FCM transport, server credentials, token lifecycle and delivery/retry handling before claiming background push is ready.
- **Production backend hardening is still an environment/deployment task.** The repository documents SQLite and the PHP built-in server as local-development choices. Production needs a supported managed database, HTTPS, backups/restore drills, logging/monitoring, rate limits and an operational deployment process.
- **Media production storage:** current upload/stream logic is implemented, but production should use durable private object storage and a CDN/media-delivery strategy rather than depending on one app-server disk.
- **Live connectivity:** verify production TURN configuration (`BEN_TURN_URLS` and the shared-secret setup) from real mobile networks. A source-code path does not prove the deployed TURN service is reachable.
- **Password recovery delivery:** configure and verify the outbound mail provider (documented environment settings include `BEN_RESEND_API_KEY` and `BEN_MAIL_FROM`) in the production environment.
- **Store monetization:** configure matching App Store / Google Play product identifiers and verify purchase receipts server-side. The wallet already handles the purchase flow, but the UI reports that some store packages may not yet be configured.

### P1 — product capability gaps

- **Collections:** cloud contract and server persistence are implemented and tested. Remaining work is two-device verification of cross-device visibility, late offline-memory reconciliation and migration of real legacy device data.
- **Messaging/live chat are polling-based, not WebSocket-based.** The inbox and chat refresh while foregrounded; this is not guaranteed instant delivery and does not replace native push for background delivery. Introduce a realtime transport when delivery latency and scale require it.
- **Live audience scaling:** the current WebRTC topology is peer-to-peer host fan-out. It can serve controlled/smaller sessions, but a global/high-viewer-count service needs an SFU/media-server architecture and capacity planning.
- **Creator withdrawal is not active.** Gift/coin accounting and earnings views exist; a compliant payout provider, identity/tax checks, withdrawal ledger and dispute/refund handling still need to be designed and integrated.

### P2 — verification and polish

- Complete a real-device matrix for camera/gallery permissions, large photo/video/audio uploads, resume/background transitions, protected media playback, MapLibre gestures/clustering, SideStore IPA installation and store builds.
- Verify deployment-only behavior with actual provider credentials and live infrastructure; mock-based CI tests cannot prove provider availability.
- Continue a screen-by-screen visual consistency pass on less frequently visited routes without changing the established BEN navigation, 3D map or turquoise brand language.

## Recommended order

1. Complete two-device collection/memory sync acceptance and maintain strict account isolation.
2. Stand up and verify production media storage, database, email and TURN services.
3. Add APNs/FCM push delivery; then decide whether to replace message/live-chat polling with a realtime transport.
4. Complete store-product/receipt setup and design the creator payout flow.
5. Run the full physical-device release matrix and publish fresh APK/IPA artifacts from the verified commit.

## Verification note

The Quality Gate linked above passed on the verified commit. Build artifacts from earlier successful commits are not proof that this newer audit commit has been packaged; build new APK/IPA artifacts from the latest branch head after the next release-candidate check.
