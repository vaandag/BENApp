# BEN Platform — Incremental Migration Plan

**Current implementation:** V369 on `ui/ben-design-system-v1`  
**Latest status:** `docs/BEN_PLATFORM_V369_STATUS.md`  
**Latest verified quality gate:** V369 Quality Gate #367 (`49135991909`) passed PHP syntax, all backend tests (including expanded account-deletion cleanup, profile privacy and live ICE configuration), Flutter Analyze and Flutter Tests.

## Stage 0 — Baseline and guardrails

- [x] Record the existing app composition root, API transport, auth/session flow and memory repositories.
- [x] Establish product-domain boundaries and non-regression invariants.
- [x] Keep `main` untouched and work on the platform branch.
- [x] Make build workflow manual-only; run it deliberately when requested.

## Stage 1 — Core contracts

- [x] Introduce the Identity contract and domain user model; retain the existing AuthService implementation.
- [x] Introduce Memory, Social, Connect and Trust repository contracts.
- [x] Introduce the Media capture contract and inject the device adapter into Memory creation.
- [x] Make Memory media uploads retry-safe with a stable upload ID, deterministic per-account filename and same-content verification.
- [x] Make `AppDependencies` the composition root for shared remote repositories and orchestration services.
- [x] Separate remote Memory repository operations from local draft/cache operations.
- [x] Scope pending offline Memory sync queues by authenticated account.
- [x] Persist the local draft owner before queueing and stop sync on account change.
- [x] Migrate legacy unscoped queue entries only after local owner verification.
- [x] Move protected media URL resolution in Home feed/story previews and 3D World/map cards behind the Media repository contract; remove the remaining screen-level ApiClient media dependency from the legacy Explore/map-detail flow.
- [x] Introduce a shared immutable cursor-page envelope for Memory and Connect notification feeds.
- [x] Preserve backend error codes and request-correlation IDs in typed client exceptions.
- [x] Carry request IDs through JSON and multipart transport failures.
- [x] Expose protected media URL resolution and authenticated headers through the Media repository contract for profile, search, detail and timeline flows.

## Stage 2 — Memory + World vertical slice

- [x] Keep Memory as the canonical domain for Story/permanent-memory semantics, privacy, expiry and ownership.
- [x] Treat World as a geospatial projection of authorized memories and places.
- [x] Add projection coverage for missing/invalid coordinates, expiry and immutable results.
- [x] Add World repository contract and API adapter for region and regional-room operations.
- [x] Resolve the visible region from the single 3D MapLibre camera after a short idle debounce.
- [x] Preserve Nominatim place bounding boxes and use searched city/district extents for region-wide memory discovery.
- [x] Add paginated place/viewport memory gallery without increasing the 300-memory map-pin cap.
- [x] Coarsen density cells adaptively when sparse clusters exceed the response-cell limit; preserve all authorized counts.
- [x] Extract camera-idle region debounce, coordinate-bucket de-duplication and stale-response handling into the testable `WorldRegionResolver`.
- [x] Add World resolver regression tests for rapid camera movement, duplicate buckets, late responses, invalid coordinates and retry.
- [x] Add account-scoped cloud Collections with owner-checked membership, idempotent legacy import and collection detail/add/remove flows.
- [ ] Verify cross-device collection visibility, legacy data migration and late offline-memory reconciliation on iOS/Android.
- [ ] Finish physical-device map lifecycle and pin reconciliation. Place search result selection and location jump to Galata Kulesi were confirmed on iPhone on 13 Dec 2026.

## Stage 3 — Social + Connect

- [x] Isolate profile lookup, user search, follow and relationship-count access behind Social.
- [x] Isolate direct messaging and notification operations behind Connect.
- [x] Preserve existing notification destinations and endpoint payloads.
- [x] Keep destination metadata in incremental Connect feed responses.
- [x] Remove generic `get/post/delete` passthroughs from the Connect contract; presentation layers use explicit domain operations only.
- [x] Save sender/conversation targets on new message notifications.
- [x] Save exact comment IDs on comment/reply/comment-like notifications and route them to the highlighted comment.
- [x] Harden memory notification target parsing and fallback lookup; do not block destination navigation on the read-status request.
- [x] Apply bilateral block filtering and rate limits to server-side user discovery.
- [x] Move live-session, live-chat, peer/signaling, regional chat, ICE and admin announcement route groups into the Connect backend module.
- [x] Add focused client-boundary tests for message ownership, notification unread/read behavior, live-chat routes and live cleanup.
- [x] Align LiveStudio host lifecycle with LiveViewer: pause peer/signal and earnings polling offscreen, retain heartbeat where the OS permits, and refresh on resume.
- [x] Add backward-compatible cursor pagination for direct-message history, retaining full-history responses for older clients and bounded 50-message pages for the updated app.
- [ ] Add native APNs/FCM transport, token lifecycle, delivery/retry handling and background notification acceptance; current inbox/chat refresh remains foreground polling.

## Stage 4 — Trust + Intelligence

- [x] Centralize report, block/unblock, blocked-user list and admin status behind Trust contracts.
- [x] Extract XP, levels, activity counters and badges behind a dedicated Progression contract and API adapter; preserve the existing /rank endpoint.
- [x] Fail closed when admin status cannot be verified.
- [x] Consolidate user + memory search orchestration behind Intelligence.
- [x] Add server-backed Trust search-visibility preference and enforce it in authenticated and anonymous Social search.
- [ ] Extend privacy filtering and authorization checks before introducing ranking/recommendation behavior.
- [x] Add authenticated password change with current-password verification and other-session revocation.
- [x] Implement email-verified account recovery with hashed one-time codes, expiry and attempt limits (V363); [ ] configure the verified Resend sender and API key in the production PHP environment.

## Stage 5 — Client expansion

- [ ] Define stable client-facing API contracts.
- [ ] Build BEN Web as another client of the same platform services.
- [ ] Evaluate desktop only after shared identity, navigation concepts and responsive design contracts are stable.

## Stage 7 — Native feature integration

- [x] Route profile editing, account deletion and password change through Social and Identity; route XP, levels and badge summaries through the dedicated Progression contract; avatar uploads remain on Media.
- [x] Route notification inbox, direct messages, regional chat, live chat and admin announcements through Connect.
- [x] Route reports, block actions and moderation through Trust.
- [x] Route regional-room creation and the single 3D map through World.
- [x] Route coin transfers/live gifts through Economy from the live UI.
- [x] Refresh the authenticated user's cached coin balance from the live-gift receipt after a successful transfer.
- [x] Persist unresolved live-gift idempotency keys per account and live room so a process restart cannot turn an ambiguous retry into a second charge. V362 isolates persistence in a testable Economy store and restores the same request key before retry.
- [x] Make coin gifts and live-room gifts idempotent using sender-scoped request keys; duplicate retries do not debit twice and conflicting key reuse is rejected.
- [x] Keep the 2D map deprecated and out of the primary navigation.
- [x] Route protected media retrieval for profile, public profile, search, fullscreen/detail and timeline paths through the Media contract.
- [ ] Finish device-level validation for camera/pin lifecycle, upload retry and moderation journeys. Notification deep-link navigation was confirmed working on iPhone on 13 Dec 2026; this does not replace tests for every notification type.
- [x] Isolate offline pending Memory synchronization by account and protect in-flight upload/create from account changes.
- [x] Persist and enforce the account's search discoverability preference through Trust and Social.
- [ ] Connect APNs/FCM native delivery if remote push notifications are required for the release scope.

## Execution rules

- One domain extraction per coherent change set.
- No rewrite of the entire app.
- No microservices before independent scaling/deployment is justified.
- No new OS or device work in this platform phase.
- Keep backward compatibility for existing app versions.
- Keep the GitHub Actions build workflow manual-only; do not trigger APK/IPA builds on every module commit.
- Run the workflow only when explicitly requested/started from GitHub Actions.

## Current implementation milestone

The client has live domain boundaries and adapters for Identity, Memory, World, Social, Connect, Trust, Intelligence, Media and Economy. `AppDependencies` is the composition root. Profile, search, comments, messaging, notification, Community, admin, live chat, media upload and memory-detail flows consume their domain repositories. The PHP backend has domain-owned helpers and route dispatchers for Identity, Memory, Social, Connect, Trust, Media, Economy and World. Existing `/api` paths and payload shapes are preserved through the public adapter and compatibility includes. The backend remains one PHP modular monolith and the database path is unchanged. The V328 through V337 quality-only workflows passed the configured PHP behavior tests, Flutter analysis and Flutter test suites. V330 is verified by #47299047436 (85 tests); V331/V332 by #47299574647 and #47300260881 (90 tests); V333 by #47300793905 (91 tests); V334/V335 by #47301898499 and #47303416746 (95 tests); V336 by #47311547976; and V337 by #47313487198 (101 tests). V335 verifies retry-safe media upload IDs and V337 moves protected media URL resolution into the Media contract for profile, search, detail and timeline flows.

## Stage 6 — Backend modular monolith

- [x] Extract Identity account deletion behind its legacy include bridge.
- [x] Extract Memory update ownership/validation logic.
- [x] Extract Social comment creation and comment reactions.
- [x] Extract Connect direct messages, notification operations, live sessions/chat and admin announcements.
- [x] Extract Trust moderation query logic.
- [x] Extract Media visibility and unreferenced-file cleanup.
- [x] Extract Economy coin transfer and live-gift transaction logic.
- [x] Add sender-scoped idempotency keys and unique ledger/gift-event indexes for retry-safe coin transactions.
- [x] Move shared HTTP, auth/session/rate limiting, schema and database bootstrap under `backend/core/`.
- [x] Move Identity, Memory, Social, Connect, Trust, Media, Economy and World API route groups behind module dispatchers while retaining the public route adapter.
- [x] Run PHP syntax and backend behavior tests through the quality-only workflow; V334 quality run #47301898499 passed.


## Latest verified increments — V340 to V362

- V340–V342: Finished remaining Explore/map-detail protected-media retrieval through Media; removed generic Connect HTTP passthrough methods; confirmed active navigation retains MapLibre 3D while legacy 2D remains outside it.
- V343–V347: Added live-gift duplicate-submit protection, server-side idempotency for coin transfers/live gifts, unique ledger/event indexes and migration tests. Identity password change verifies the existing password, preserves the current session and revokes other account sessions.
- V348–V351: Added pull-to-refresh to Trust settings; enforced bilateral block rules on direct profiles, follower/following, notification feeds/unread counts and live discovery/viewer counts.
- V352–V357: Updated cached wallet from the server receipt and repaired/verified LiveChatPanel after an intermediate persistence attempt caused a Dart syntax failure.
- V358–V361: Added per-IP/account World geocoding limits and a global cache-miss provider limit; added and corrected regression tests for World cache behavior and bilateral Trust filtering in live discovery.
- V362: Added account- and live-room-scoped persistent pending live-gift request storage in an isolated Economy service. Restarts retain the same idempotency key, invalid/corrupt records are discarded, and five focused Flutter tests cover restoration, account/room isolation, clear behavior and invalid payloads.

Latest quality verification: V362 run #145 (47326393082) passed PHP syntax, API router and all configured backend behavior checks (including password change, coin idempotency, notifications, live sessions and World regions), Flutter Analyze and Flutter tests. This verifies repository tests, not physical-device behavior or production provider configuration.

## Latest implementation increments — V363 to V364

- V363: Implemented email-based password recovery with hashed single-use codes, expiry/attempt limits, rate limits, session revocation and the Flutter recovery entry point. Resend production configuration remains an operator task.
- V364: Hardened notification deep links and made read-status writes non-blocking for destination navigation.
- V364: Map place results now retain provider bounding boxes. A city/district selection queries memories across that searched area, shows the area count and opens a paginated 100-item gallery. Ordinary map pins remain capped at 300 and viewport-scoped.
- V364: Density aggregation widens cells when the response limit would otherwise truncate sparse locations; backend regression cases cover sparse groups and the one-cell limit.
- V365: Corrected the Nominatim place-search HTTP Accept header to use actual CRLF delimiters and added a regression test that inspects the generated stream context.
- V366: Added conservative legacy notification destination recovery from the original like/comment event rows when actor, recipient and exact event timestamp produce one unique memory match; ambiguous records remain unresolved.
- V364: Place-bound parsing, invalid-bound fallback and region-search behavior have focused PHP/Flutter test coverage in the repository. These tests have not been run as part of this update.


## Latest implementation increments — V367

- V367: Removed virtual wallet coin balances from public user-profile (`GET /users/{id}`) and user-search (`GET /users?q=`) response payloads. Public XP and relationship/profile fields remain available; authenticated identity/session payloads continue to carry the signed-in user's own balance.
- V367: Added `backend/tests/social_profile_privacy_test.php` and wired it into the Quality Gate. The test covers authenticated viewers, anonymous viewers and owner-only email behavior.
- V367: Quality Gate #344 (`49133939420`) passed PHP syntax, all backend behavior tests, Flutter Analyze and Flutter Tests.
- Device checks reported by the user: iPhone place search selection moves the map to the selected result; notification taps open their destination. Further map lifecycle, upload retry, moderation, and two-device live-stream checks remain open.
- Live-stream release dependency: the API supports coturn REST credentials through `BEN_TURN_URLS` and `BEN_TURN_SHARED_SECRET`; without these it returns public STUN servers only, which can fail across some NAT/network combinations. Confirm production TURN configuration and two-device connectivity before launch.
- Password recovery release dependency: configure `BEN_RESEND_API_KEY` and `BEN_MAIL_FROM` with a verified sender in the production PHP environment. Without them, recovery requests fail closed with HTTP 503 rather than pretending an email was sent.
- Store distribution remains separate from SideStore testing: the current iOS workflow creates an unsigned IPA, and the Android workflow creates a debug APK. App Store / Google Play release builds need signing and store-specific configuration.


## Latest implementation increments — V368

- V368: Extracted live ICE configuration into a deterministic, testable server helper.
- V368: Validates and de-duplicates configured `turn:`/`turns:` URLs, rejects malformed ports/schemes, retains public STUN fallback, and creates one-hour per-user coturn REST credentials.
- V368: Shared TURN secret remains server-side; when URLs or secret are missing/invalid, the API safely returns STUN-only configuration and `turn_available=false`.
- V368: Added `backend/tests/live_ice_config_test.php` for URL filtering, duplicate removal, time-scoped username, HMAC signature, missing secret, invalid URLs and secret non-disclosure.
- V368: Quality Gate #352 (`49134487042`) passed PHP syntax, backend behavior tests, Flutter Analyze and Flutter Tests.
- Production still needs a reachable TURN service and `BEN_TURN_URLS` / `BEN_TURN_SHARED_SECRET` configured in the PHP environment. Passing the configuration test does not prove relay connectivity; a two-device test across separate networks remains mandatory.

- V368 release audit: Android `targetSdk=36` is aligned with Google Play's current Android 16/API 36 requirement for new apps; iOS deployment target is 15.5 and usage descriptions are present. The iOS project bundle ID is still a placeholder (`com.example.mobile`) while Android uses `com.ben.app`; reserve the final Apple identifier before store submission.
- V368: Added an iOS workflow preflight that requires Xcode 26+ and iOS 26 SDK+, matching Apple's current App Store Connect upload baseline. The workflow still emits an unsigned SideStore IPA and does not perform App Store signing.


## Latest implementation increments — V369

- V369: Live viewer now exposes an in-context “report live” action and submits it through the existing Trust report API; it is wired from live discovery and notification deep links.
- V369: Account deletion now removes live chat messages, live gifts, notification device registrations, user privacy settings, password-recovery codes and admin announcements where the deleted user was sender or recipient.
- V369: Account deletion also removes notifications where the deleted account was actor or the destination is the deleted account/content/live/comment, and clears reviewer IDs from moderation records that remain valid.
- V369: Expanded `backend/tests/account_deletion_test.php` verifies cleanup while preserving unrelated users' live messages, gifts, device registrations, privacy settings, recovery codes, notifications, announcements, and moderation reports.
- V369: Added `test/trust_safety_actions_test.dart` for the live-report action.
- V369: Quality Gate #367 (`49135991909`) passed PHP syntax, all backend tests, Flutter Analyze and Flutter Tests.
- Remaining release blockers are operational and legal rather than this code set: production TURN service/configuration and two-device network test; verified password-recovery email provider; finalize App Store Bundle ID and legal/operator information; complete media/map/moderation device acceptance; store-signed builds; deploy V367–V369 backend changes after code freeze.

- V369 release scope note: in-app notification list/badge use foreground polling; APNs/FCM token registration and server-side remote push delivery are not wired. Treat remote push as a separate launch dependency unless the initial store release is explicitly in-app notifications only.
