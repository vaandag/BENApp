# BEN Core V1 — Memory Lifecycle Slice

## Added
- The server-backed Memory repository is decorated with a Core event publisher.
- Successful create/update/delete and like/save operations publish typed events only after the underlying repository returns successfully.
- Create requires a positive server ID. A local draft/queue write or a missing API ID is not a MemoryCreated event.
- Lifecycle events carry account ownership and safe projection metadata (Story, journal and location flags), not private content or media URLs.
- The decorator preserves the existing 3D map viewport and density-query contracts.
- Profile listens for its own account's lifecycle events and reloads its canonical own-memory projection.
- Home listens for current-account like/save changes and updates visible feed reaction state.
- MainScreen remains the shared owner of the current feed/map memory list; the existing offline draft queue remains account-scoped and server-authoritative.

## Rules
- Repository success is required before publishing.
- Failed writes and unconfirmed creates publish nothing.
- Events are refresh signals, not a replacement for querying the canonical Memory repository.
- Account-scoped consumers ignore events from other accounts.
