# BEN Platform — Incremental Migration Plan

**Current baseline:** V292 on `ui/ben-design-system-v1`

## Stage 0 — Baseline and guardrails

- [x] Record the existing app composition root, API transport, auth/session flow and memory repositories.
- [x] Establish product-domain boundaries and non-regression invariants.
- [x] Keep `main` untouched and work on the platform branch.
- [x] Make build workflow manual-only; run it deliberately when requested.

## Stage 1 — Core contracts

- [x] Introduce the Identity contract and domain user model; retain the existing AuthService implementation.
- [x] Introduce Memory, Social, Connect and Trust repository contracts.
- [x] Introduce the Media capture contract and inject the device adapter into Memory creation.
- [x] Make `AppDependencies` the composition root for shared remote repositories and orchestration services.
- [x] Separate remote Memory repository operations from local draft/cache operations.
- [ ] Continue removing remaining direct transport construction from feature screens.
- [ ] Define shared pagination, error and request-correlation conventions.

## Stage 2 — Memory + World vertical slice

- [x] Keep Memory as the canonical domain for Story/permanent-memory semantics, privacy, expiry and ownership.
- [x] Treat World as a geospatial projection of authorized memories and places.
- [x] Add projection coverage for missing/invalid coordinates, expiry and immutable results.
- [x] Add World repository contract and API adapter for region and regional-room operations.
- [x] Resolve the visible region from the single 3D MapLibre camera after a short idle debounce.
- [ ] Continue testing map lifecycle, pin reconciliation and notification-to-memory deep links before visual changes.
- [ ] Add device coverage for region changes during camera movement and location jumps.

## Stage 3 — Social + Connect

- [x] Isolate profile lookup, user search, follow and relationship-count access behind Social.
- [x] Isolate direct messaging and notification operations behind Connect.
- [x] Preserve existing notification destinations and endpoint payloads.
- [x] Apply bilateral block filtering and rate limits to server-side user discovery.
- [x] Move live-session, live-chat, peer/signaling, regional chat, ICE and admin announcement route groups into the Connect backend module.
- [ ] Add focused tests for message ownership, unread counts and live cleanup at the client boundary.

## Stage 4 — Trust + Intelligence

- [x] Centralize report, block/unblock, blocked-user list and admin status behind Trust contracts.
- [x] Fail closed when admin status cannot be verified.
- [x] Consolidate user + memory search orchestration behind Intelligence.
- [ ] Extend privacy filtering and authorization checks before introducing ranking/recommendation behavior.
- [ ] Extract account controls and privacy preferences incrementally.

## Stage 5 — Client expansion

- [ ] Define stable client-facing API contracts.
- [ ] Build BEN Web as another client of the same platform services.
- [ ] Evaluate desktop only after shared identity, navigation concepts and responsive design contracts are stable.

## Execution rules

- One domain extraction per coherent change set.
- No rewrite of the entire app.
- No microservices before independent scaling/deployment is justified.
- No new OS or device work in this platform phase.
- Keep backward compatibility for existing app versions.
- Keep the GitHub Actions build workflow manual-only; do not trigger APK/IPA builds on every module commit.
- Run the workflow only when explicitly requested/started from GitHub Actions.

## Current implementation milestone

The client has live domain boundaries for Identity, Memory, World, Social, Connect, Trust, Intelligence and Media. The PHP backend has domain-owned helpers and route dispatchers for Identity, Memory, Social, Connect, Trust, Media, Economy and World. Existing `/api` paths and payload shapes are preserved through the public adapter and legacy include bridges. The backend remains one PHP modular monolith and the database path is unchanged.

## Stage 6 — Backend modular monolith

- [x] Extract Identity account deletion behind its legacy include bridge.
- [x] Extract Memory update ownership/validation logic.
- [x] Extract Social comment creation and comment reactions.
- [x] Extract Connect direct messages, notification operations, live sessions/chat and admin announcements.
- [x] Extract Trust moderation query logic.
- [x] Extract Media visibility and unreferenced-file cleanup.
- [x] Extract Economy coin transfer and live-gift transaction logic.
- [x] Move shared HTTP, auth/session/rate limiting, schema and database bootstrap under `backend/core/`.
- [x] Move Identity, Memory, Social, Connect, Trust, Media, Economy and World API route groups behind module dispatchers while retaining the public route adapter.
- [ ] Run the existing PHP behavior suite through the legacy compatibility includes during the next user-started Run workflow verification.
