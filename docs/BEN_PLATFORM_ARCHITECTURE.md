# BEN Platform — Architecture Baseline

**Status:** Accepted direction  
**Baseline:** V235  
**Working branch:** `ui/ben-design-system-v1`

## Product definition

BEN is a connected digital-life platform that brings together people, places, time and memories. The current Flutter application is the first BEN client, not the boundary of the product.

The platform is organized around product capabilities and shared services, not around individual screens. A capability owns its domain rules and data access; clients present those capabilities through a consistent BEN experience.

## Product domains

| Domain | Responsibility | Existing foundation |
|---|---|---|
| World | 3D map, places, geospatial discovery and memory locations | MapLibre screens and location services |
| Memory | Stories, permanent memories, media, collections and memory tree | `Memory`, `PhpMemoryRepository`, memory screens |
| Social | Profiles, follows, relationships and communities | Profile, community and user APIs/screens |
| Connect | Direct messages, notifications and live sessions | Messages, notifications and live modules |
| Intelligence | Search, discovery and future recommendations | Global search and explore |
| Trust | Privacy, blocking, reporting, moderation and account controls | Trust/safety screens and backend authorization |

These are product boundaries. They do not imply separate servers or databases today.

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
    world/{domain,data,presentation}
    memories/{domain,data,presentation}
    social/{domain,data,presentation}
    connect/{domain,data,presentation}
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
    memories/
    social/
    connect/
    intelligence/
    trust/
  tests/
```

The target layout is a migration destination, not permission to move live routes in one large change. Preserve the current public entry point and route behavior while extracting one domain at a time.

## Data ownership

- Remote account content and relationships are authoritative on the BEN API.
- Local persistence supports drafts, cache and explicitly queued offline work.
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
