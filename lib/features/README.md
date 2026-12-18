# BEN Flutter feature boundaries

Product capabilities live under this directory. A feature may contain:

- `domain/`: entities, value objects, repository contracts and application-level domain services; no Flutter widgets or HTTP imports.
- `data/`: API/local adapters and serialization.
- `presentation/`: screens, state/controllers and feature widgets.

## Extracted client boundaries

| Feature | Current boundary | Existing integration |
|---|---|---|
| Identity | `IdentityRepositoryContract`, `BenUser` | `AuthService` implements the contract; app bootstrap and account entry depend on the interface |
| Memories | `MemoryRepositoryContract` | PHP adapter is injected; local drafts/cache remain a separate service |
| Collections | `CollectionRepositoryContract`, `ApiCollectionRepository` | Account-scoped collection records, safe legacy import and server-verified memory membership |
| World | `WorldRepositoryContract`, `ApiWorldRepository`, `WorldMemoryProjection` | 3D MapLibre screen resolves the visible region through the injected repository; region labels and regional room identities use the World API |
| Social | `SocialRepositoryContract` | User search, public profiles, follow action and profile counts use the Social adapter |
| Connect | `ConnectRepositoryContract` | Messaging, notifications, live listings, live studio and WebRTC viewer operations use the injected Connect adapter |
| Trust | `TrustRepositoryContract` | Reports, blocks, blocked-user management and fail-closed admin check use the Trust adapter |
| Intelligence | `DiscoverySearchService` | Global discovery combines Social and Memory independently, deduplicates results, excludes the current user/expired memories and preserves partial results when one source fails |
| Media | `MediaCaptureContract` | Memory creation uses the device capture adapter through app dependencies; backend media visibility is in `backend/modules/media/` |
| Economy | `EconomyRepositoryContract`, `ApiEconomyRepository` | Coin transfers and live gifts use the existing Economy API routes through the shared app dependency graph |
| Progression | `ProgressionRepositoryContract`, `ProgressionPreview`, `ApiProgressionRepository` | XP, levels and badge summaries use the dedicated Progression API module; profile and memory tree depend on this boundary |

The current Connect implementation lives under `features/messages/` for compatibility with the existing folder and imports. It is a Connect capability; the directory can be renamed after call sites are migrated safely.

Shared transport, token storage, persistence primitives, application event bus and design tokens belong in `lib/core/`. `AppDependencies` is the composition root and exposes one shared `AppEventBus`. Session lifecycle changes are the first event family; feature-domain events are added as each vertical slice is connected. Reusable presentation pieces remain in the existing shared widgets location until they can be moved safely.

## Migration guardrails

- Keep existing API endpoints and payloads unchanged while extracting client boundaries.
- Keep remote account content server-authoritative; local storage remains an offline workspace/cache.
- Use `AppDependencies` as the composition root for shared repositories and services.
- Keep feature-to-feature orchestration in domain/application services, not presentation screens.
- Preserve the five-tab navigation, 3D MapLibre map, pins, Story/permanent-memory semantics and notification deep links.

See [BEN Platform Architecture](../../docs/BEN_PLATFORM_ARCHITECTURE.md) and [Migration Plan](../../docs/BEN_PLATFORM_MIGRATION_PLAN.md).
