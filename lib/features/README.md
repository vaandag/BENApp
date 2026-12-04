# BEN Flutter feature boundaries

Product capabilities live under this directory. A feature may contain:

- `domain/`: entities, value objects and repository contracts; no Flutter widgets or HTTP imports.
- `data/`: API/local adapters and serialization.
- `presentation/`: screens, state/controllers and feature widgets.

Shared transport, auth, persistence primitives and design tokens belong in `lib/core/`. Reusable presentation pieces belong in `lib/shared/` or the existing shared widgets location until they can be moved safely.

Current migration starts with `memories/`. Other domain folders are introduced as their capabilities are extracted; do not create empty scaffolding solely to imply completion.

See [BEN Platform Architecture](../../docs/BEN_PLATFORM_ARCHITECTURE.md).
