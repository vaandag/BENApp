# BEN Core V1 — Architecture and Implementation Baseline

**Working branch:** `ui/ben-design-system-v1`  
**Audit baseline:** `96029e5f7279c8e666250ae3a254bc1100f29c03`  
**First implementation slice:** AppEventBus + session lifecycle events  
**Status:** Incremental implementation; not a completed platform rewrite

## 1. What already exists

The repository is not starting from zero. The following foundations were verified in the audit baseline:

### Flutter client
- `AppDependencies` is already the composition root. It creates one shared `ApiClient`, Identity/Auth, Memory, Social, Connect, Trust, Economy, World and Media adapters, plus Intelligence orchestration and local memory storage.
- Feature-owned repository contracts exist for Identity, Memory, Social, Connect, Trust, Economy, World and Media. Intelligence composes Social and Memory search.
- Screens receive most long-lived repositories through constructor injection from the main application shell.
- The API client centralizes URL construction, auth headers, request IDs, timeouts, error mapping, protected media URI resolution and retry-safe GET behavior.
- Local memory drafts/cache and pending synchronization are separate from server-authoritative account memories.

### PHP backend
- The backend is a modular monolith, with domain-owned route handlers and migration definitions under `backend/modules/`.
- Shared HTTP, authentication, database, schema and route composition are under `backend/core/`.
- `backend/public/index.php` is a public adapter. Existing API routes and response envelopes are intentionally preserved.

### Product domains
- World owns geographic discovery and map projections; Memory remains canonical for memory content, ownership, privacy, Story/permanent semantics and expiry.
- Social owns profiles, follows, comments, communities and progression-facing APIs.
- Connect owns messaging, in-app notifications and live communication.
- Trust owns moderation, blocks and privacy controls.
- Media owns protected upload and delivery boundaries.
- Intelligence orchestrates discovery without taking ownership of Social or Memory data.

## 2. Gaps confirmed by the source audit

1. There is no shared in-process application event bus in the Flutter composition root. Cross-screen refreshes are still handled by local callbacks, explicit reloads and individual widget state.
2. Session state is coordinated by `BENApp`, while `AuthService.currentUser` and `ApiClient.token` are static mutable values. The next identity step should move consumers toward a single typed session state without breaking the existing auth adapter.
3. Repository contracts describe feature operations, but there is not yet one documented event vocabulary for cross-feature reactions such as memory-created, comment-added, message-received and notification-updated.
4. Server-authoritative persistence and client-side refresh triggers must remain distinct. An in-process event must never be mistaken for a confirmed server write.
5. The existing platform status notes APNs/FCM remote delivery is not connected. In-app inbox polling is not equivalent to background push delivery.
6. Other release risks remain outside this Core refactor: physical-device map/pin lifecycle, media retry/device acceptance, TURN reachability, production email configuration, release signing and production deployment.

## 3. BEN Core V1 responsibilities

BEN Core is the shared application runtime, not a second backend and not a replacement for feature domains.

| Core service | Responsibility | Rule |
|---|---|---|
| Composition root | Build one dependency graph per app runtime | No repository construction inside screens |
| Session context | Expose the active account transition | User-scoped caches clear on account switch/sign-out |
| App event bus | Notify interested modules that a confirmed app event occurred | Events are transient signals, not storage |
| Navigation/deep links | Resolve destinations through typed route contracts | No feature imports another feature's screen to navigate |
| Network boundary | Shared API, auth, errors, request IDs and safe media | Keep HTTP details out of presentation |
| Persistence/sync | Separate server truth, cache, drafts and queued operations | Never mark a draft synced before server confirmation |
| Reliability | Cross-feature tests and safe diagnostics | No secret/token/body leakage into logs |

## 4. Event model and ownership rules

A feature owns the event it publishes. Other features may subscribe, then refresh through their own repository contract.

Initial event flow:

```text
BENApp bootstrap / login / logout
              |
              v
        BEN Core EventBus
              |
              v
      SessionChanged(account)
              |
     +--------+---------+
     |                  |
     v                  v
 clear old-account   load active-account
 cached state        scoped resources
```

The first implementation publishes typed `SessionChanged` events when the session is restored, authenticated or signed out. A replaying session stream lets modules that subscribe after bootstrap receive the current account context. Account-scoped subscriptions also receive the sign-out event for the account that just ended.

Planned feature event vocabulary (introduced only alongside the corresponding verified write paths):
- Memory: `memoryCreated`, `memoryUpdated`, `memoryDeleted`, `memoryReactionChanged`.
- Social: `profileChanged`, `followChanged`, `commentCreated`, `commentDeleted`.
- Connect: `messageSent`, `conversationRead`, `notificationFeedChanged`, `liveSessionChanged`.
- World: `visibleRegionChanged`, `mapProjectionInvalidated`.
- Economy/Progression: `coinBalanceChanged`, `progressionChanged`.

Do not publish a success event before the authoritative operation succeeds. For example, `MemoryCreated` must be emitted only after the Memory repository returns the server-confirmed record/ID. Consumers re-query through their own domain contract rather than trusting an event payload as a full record.

Events are in-process and account-scoped. They do not replace backend notification creation, database transactions, API responses, realtime transport or APNs/FCM.

## 5. Dependency direction

```text
Presentation (screens/widgets)
       |
       v
Feature presentation controllers / application services
       |
       +----> Feature domain contracts
       |             |
       |             v
       |       Feature data adapters
       |             |
       |             v
       |       BEN Core API / persistence
       |
       +----> BEN Core AppEventBus (signals only)

Backend:
Public HTTP adapter -> Backend Core router -> Domain module -> SQLite
```

Rules:
1. Presentation may depend on feature contracts and shared Core services, never directly on another feature's data adapter.
2. A feature must not import another feature's presentation layer.
3. Cross-feature workflows use application-level orchestration and typed events; data is fetched from the owning feature.
4. Backend authorization and privacy checks remain authoritative.
5. Existing public API paths, payloads, map engine, navigation and stored data remain compatible during incremental work.

## 6. Implementation stages

### Stage 0 — Audit and guardrails
- [x] Verify the active branch and current source baseline.
- [x] Identify existing contracts, composition root and backend modular monolith.
- [x] Record confirmed gaps and non-regression rules.

### Stage 1 — Core runtime and session
- [x] Add a typed in-process AppEventBus.
- [x] Register one bus in AppDependencies.
- [x] Publish typed events for session restore, authentication and sign-out.
- [x] Scope events to the account that became active or ended.
- [x] Replay the current session to late subscribers.
- [x] Add focused event-bus tests.
- [ ] Move static session/token reads behind a typed session context after all consumers are inventoried.

### Stage 2 — Memory lifecycle integration
- [x] Emit server-confirmed memory create/update/delete and like/save events through an event-publishing Memory repository decorator.
- [x] Subscribe the Profile memory projection to lifecycle changes and the Home reaction state to like/save changes; MainScreen continues to pass the shared memory list to the feed and 3D map.
- [x] Add repository/event tests for confirmed writes, missing server IDs, failed writes and reaction state.
- [ ] Add an end-to-end cross-feature test for memory create -> feed/profile/map refresh.
- [ ] Preserve Story/permanent-memory, privacy, expiry and map clustering rules.

### Stage 3 — Social and Connect integration
- [ ] Emit comment, follow, message and notification-feed events at confirmed operation boundaries.
- [ ] Keep notification destination parsing centralized.
- [ ] Add event-to-destination and unread-count synchronization tests.

### Stage 4 — World, Progression and Economy
- [ ] Connect map projection invalidation to canonical Memory/World changes.
- [ ] Connect XP/badges and coin receipts without client-side duplicate ledgers.
- [ ] Add account-switch, offline/reconnect and stale-response tests.

### Stage 5 — Reliability and client expansion
- [ ] Add request/operation correlation conventions across feature services.
- [ ] Add observability that excludes credentials and private payloads.
- [ ] Define stable API contracts for a future BEN Web client only after native contracts stabilize.

## 7. Explicit non-goals

- No wholesale rewrite of Flutter screens.
- No microservices, new database or new backend deployment topology.
- No new map engine or 2D replacement.
- No event pretending a local draft write succeeded on the server.
- No changes to user data, API contracts or account permissions as part of the first Core slice.
- No APK/IPA build; those remain user-started.

## 8. Definition of done for a cross-feature feature

A workflow is not complete merely because its source screen works. It must have:
1. One canonical data owner and a documented write contract.
2. An explicit event emitted only after success, or a documented reason why events are not applicable.
3. Subscribers that query through their own feature contract.
4. Account/privacy/expiry rules enforced on the server.
5. Tests for the source operation and at least one cross-feature consumer.
6. No regression in navigation, MapLibre 3D pins, Story/permanent memory, or notification deep links.
