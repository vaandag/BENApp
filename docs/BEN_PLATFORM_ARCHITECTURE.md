# BEN Platform — Architecture Baseline

**Status:** Accepted direction  
**Baseline:** V328  
**Working branch:** `ui/ben-design-system-v1`

## Product definition

BEN is a connected digital-life platform that brings together people, places, time and memories. The current Flutter application is the first BEN client, not the boundary of the product.

The platform is organized around product capabilities and shared services, not around individual screens. A capability owns its domain rules and data access; clients present those capabilities through a consistent BEN experience.

## Product domains

| Domain | Responsibility | Existing foundation |
|---|---|---|
| World | 3D map, places, geospatial discovery and memory locations | MapLibre screens, location services and backend region/room routes |
| Memory | Stories, permanent memories, media and memory tree | `Memory`, `PhpMemoryRepository`, memory screens |
| Collections | Account-scoped saved groups of owned memories | `CollectionRepositoryContract`, cloud collection routes under the Memories backend module |
| Social | Profiles, follows, relationships and communities | Profile, community and user APIs/screens |
| Connect | Direct messages, notifications and live sessions | Messages, notifications, live-session, regional chat and admin announcement routes |
| Intelligence | Search, discovery and future recommendations | DiscoverySearchService orchestrating Social and Memory repositories |
| Economy | Coin balance, transfers and virtual gifts | Existing coin API behavior; backend Economy module extracted |
| Progression | XP, levels, activity milestones and badges | Dedicated backend Progression module and typed Flutter repository boundary |
| Trust | Privacy, blocking, reporting, moderation and account controls | Trust repository contract, API adapter, block/report/admin routes and moderation module |

Identity is also represented as a client capability: `IdentityRepositoryContract` owns the app-facing session/login/register boundary, `BenUser` is its domain model, and the existing `AuthService` is the current implementation.

These are product boundaries. They do not imply separate servers or databases today.

## Client extraction status

- **Identity:** contract and domain user model are in place; AuthService implements the boundary, account deletion is routed through Identity and the composition root registers it.
- **Memory:** remote contract and PHP adapter own list/detail/create/update/delete/like/save operations; local offline drafts/cache remain separate. Uploads are delegated to Media.
- **Collections:** the Flutter Collections contract/API adapter provides account-scoped cloud collections, collection details, server-verified memory membership and idempotent opt-in migration from local collections. Collections remain a Memories subdomain on the backend.
- **World:** `WorldRepositoryContract` and `ApiWorldRepository` resolve geographic labels and regional rooms; Community and the single MapLibre 3D surface consume World. `WorldMemoryProjection` filters expired and invalid/unlocated memories. The legacy 2D screen is deprecated and not used as the primary map.
- **Social:** user search, public profile, follow, profile editing, comments/replies and comment reactions use the Social contract; server search filters bilateral block relationships and is rate-limited.
- **Connect:** direct messages, notification inbox/read/count, regional chat, live chat/signaling and admin announcement operations use named Connect methods; the current implementation folder remains `features/messages/` for compatibility. External APNs/FCM push delivery is still a separate integration.
- **Trust:** report, block/unblock, blocked-user list, admin moderation, fail-closed admin checks and the server-backed account search-visibility preference use the Trust contract. Social search enforces the saved preference for authenticated and anonymous queries.
- **Intelligence:** the discovery service combines Social users and Memory results, filters the current user and avoids requests for short queries.
- **Progression:** `ProgressionRepositoryContract` and `ApiProgressionRepository` expose XP, level, badge, activity-count and XP-breakdown summaries from the existing `/rank` endpoint.
- **Media:** Memory creation consumes a device media-capture contract; avatar and memory-media uploads use the Media repository; memory uploads accept a stable per-memory upload ID so identical retries resolve to the same private media path; protected delivery and local-file persistence behavior are retained.

The PHP server remains a modular monolith. Product routes now dispatch through domain handlers under `backend/modules/`; `backend/public/index.php` is retained as a thin public adapter for health, protected file streaming, legacy media relocation and module dispatch.


## Backend extraction status

Backend domain code and route groups are separated into Identity, Memories, Social, Connect, Trust, Media, Economy, World and Progression modules. The public URL contract remains in place through module dispatchers.

- **Identity:** registration, login, current-session lookup/logout and account deletion.
- **Memories:** feed/detail, creation, edit, deletion and like/save; owner-verified update rules remain in the Memory helper.
- **Social:** user/profile lookup, follow relationships, comments/replies and comment reactions.
- **Progression:** XP, level, activity counts, XP breakdown and badge summaries are served by the dedicated /rank route and Progression service.
- **Collections:** user-owned collections and memory membership are stored and authorized by the Memories module; legacy device IDs are retained as per-account idempotency keys during import.
- **Connect:** conversations and messages, notification list/read/feed/device registration, live sessions/chat/peer signaling, regional chat, ICE settings and admin announcements.
- **Trust:** block/unblock, blocked-user list, report creation, admin status and moderation review.
- **Media:** avatar and media upload routes, protected media visibility and unreferenced-file cleanup. Protected byte-range streaming remains in the public adapter.
- **Economy:** coin transfers and live gifts.
- **World:** region resolution uses a 30-day coordinate-bucket cache; regional room creation is idempotent, and the cache is owned by the World module.

Shared HTTP, session authentication/rate limiting, schema migrations and database bootstrap are under `backend/core/`. Existing public include files are compatibility bridges. The SQLite file remains at `backend/data/ben.sqlite`.

No public API path or response envelope was intentionally changed by these extractions. The V328 quality-only workflow passed PHP syntax and behavior tests, Flutter analysis and 74 Flutter tests. APK/IPA builds remain manual/user-started and are not part of the quality workflow.

## Shared platform foundation

- **Identity and access:** authenticated identity, token lifecycle and authorization.
- **API boundary:** one configured transport, consistent errors, timeouts and upload handling.
- **Persistence:** server is authoritative for shared account content; local storage is a cache/offline workspace, not a competing source of truth.
- **Media:** upload, protected delivery, ownership and lifecycle.
- **Synchronization:** explicit pending-operation handling, retry policy and conflict rules.
- **Design system:** tokens, components, navigation and interaction conventions.
- **Observability:** request IDs, safe diagnostics and actionable failure states.

## Runtime architecture decision

Keep the PHP backend as a **modular monolith** for now. Keep Flutter as a modular client. Do not introduce microservices, a new database, a new map engine or an operating system project as part of this migration.

The API and domain boundaries should make later extraction possible without paying that operational cost prematurely.

## Dependency rules

1. Presentation depends on domain contracts, not on HTTP details.
2. Feature data adapters implement feature-owned repository contracts.
3. Cross-feature calls go through explicit contracts or application-level orchestration; avoid importing another feature's presentation layer.
4. Shared infrastructure lives in `core`; product rules stay in `features`.
5. Backend authorization is enforced server-side. Client-supplied owner IDs are never trusted for protected writes.
6. Existing API paths and serialized payloads remain compatible unless a separately reviewed migration says otherwise.
7. Existing screens, navigation and user data must keep working during incremental extraction.

## Flutter target layout

```text
lib/
  app/                       # bootstrap, routing, app lifecycle
  core/                      # network, auth, persistence, media, sync, design
  features/
    identity/{domain,data,presentation}
    world/{domain,data,presentation}
    memories/{domain,data,presentation}
    collections/{domain,data,presentation}
    progression/{domain,data,presentation}
    social/{domain,data,presentation}
    messages/{domain,data,presentation} # Connect capability; folder rename deferred
    intelligence/{domain,data,presentation}
    trust/{domain,data,presentation}
  shared/                    # genuinely cross-feature UI and utilities
```

## Backend target layout

```text
backend/
  public/                    # HTTP entry point and public assets
  core/                      # auth, database, HTTP, security primitives
  modules/
    world/
    identity/
    memories/
    social/
    connect/
    progression/
    trust/
    media/
    economy/
  tests/
```

Intelligence is currently a Flutter-side orchestration service over Social and Memories, not a separate PHP module. Collections are a Memories subdomain rather than an independent backend module. The target layout is being reached incrementally. The public entry point and compatibility includes remain during transition; route handlers and domain logic are delegated to module-owned files.

## Data ownership

- Remote account content and relationships are authoritative on the BEN API.
- Local persistence supports drafts and cache; explicitly queued offline work is scoped to the authenticated account.
- Pending Memory sync records their owner before queueing. Legacy unscoped entries migrate only after the stored Memory owner matches the current account; an account switch stops the in-flight sync loop.
- A successful local write must not be presented as server-synced until the server confirms it.
- Memory IDs, owner identity, privacy and expiry are validated at the API boundary.
- World map points are projections of authorized memory/place data, not a separate duplicate memory store.

## Non-regression invariants

- Preserve the five-tab navigation: BEN, Harita, +, Mesajlar, Profil.
- Keep MapLibre 3D as the only map experience; do not substitute a 2D map.
- Preserve map pins, cluster behavior, camera/location behavior and memory deep links.
- Preserve Story versus permanent memory semantics and Anı Ağacı.
- Preserve the turquoise create action and existing BEN visual identity.
- Preserve notification deep links, messages, live sessions and trust/safety behavior.
- Keep current backend endpoints compatible during the first migration stages.

## Definition of done for each extraction

- Domain contract is documented and covered by focused tests.
- Data adapter is injected from the application composition root.
- Presentation no longer constructs its own transport or reaches into another feature's UI.
- API compatibility and authorization tests pass.
- Flutter analyze, Flutter tests, PHP syntax and relevant PHP behavior tests pass.
- No navigation, map or data regression is introduced.


## V328 completion boundary

The native Flutter client has repository-backed feature flows for Identity, Memory, Social, Connect, Trust, Media, World and Economy, with Intelligence orchestration for discovery. The remaining native work is primarily physical-device regression coverage for map/camera/pin lifecycle, upload retry, notification deep links and moderation journeys, plus shared pagination/error/request-correlation conventions.

The in-app notification inbox and destination routing are implemented. Native remote push delivery through production APNs/FCM credentials and handlers is not yet complete. BEN Web and desktop remain future clients, outside the current native-client completion percentage. See `docs/BEN_PLATFORM_V328_STATUS.md` for the module-by-module estimate and evidence.
