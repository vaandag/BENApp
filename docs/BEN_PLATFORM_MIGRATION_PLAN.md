# BEN Platform — Incremental Migration Plan

**Starting point:** V235 on `ui/ben-design-system-v1`

## Stage 0 — Baseline and guardrails

- Record the existing app composition root, API transport, auth/session flow and memory repositories.
- Establish product-domain boundaries and non-regression invariants.
- Keep `main` untouched and work on the platform branch.
- Run CI after each coherent batch.

## Stage 1 — Core contracts

- Introduce explicit repository contracts in each feature's domain layer.
- Make `AppDependencies` the only composition root for long-lived services.
- Separate remote source-of-truth operations from local cache/offline operations.
- Define API error, pagination and identity conventions.
- Do not change endpoint payloads or user-facing flows during this stage.

## Stage 2 — Memory + World vertical slice

- Make Memory the canonical domain for story/permanent-memory rules, media, privacy, expiry and ownership.
- Treat World as a geospatial projection of authorized memories and places.
- Keep MapLibre 3D, existing pins, clusters, camera resolution and memory detail navigation intact.
- Add tests for memory-to-map projection and deep links before changing map presentation.

## Stage 3 — Social + Connect

- Isolate profile/follow/community capabilities.
- Isolate direct messaging, notification routing and live-session capabilities.
- Preserve notification destination behavior and server-side authorization.
- Add contract tests around message ownership, unread counts and live cleanup.

## Stage 4 — Trust + Intelligence

- Centralize privacy, blocks, reports, moderation and account controls under Trust contracts.
- Consolidate search and discovery behind stable query interfaces.
- Add ranking/recommendation behavior only after privacy filtering and authorization are guaranteed.

## Stage 5 — Client expansion

- Define stable client-facing API contracts.
- Build BEN Web as another client of the same platform services.
- Evaluate desktop only after shared identity, navigation concepts and responsive design contracts are stable.

## Execution rules

- One domain extraction per coherent change set.
- No rewrite of the entire app.
- No microservices before independent scaling/deployment is justified.
- No new OS or device work in this platform phase.
- Keep backward compatibility for existing app versions.
- Run CI and inspect artifacts before calling a release ready.

## First implementation milestone

Create the domain-owned Memory repository contract and inject the existing PHP adapter through `AppDependencies`. Keep the existing concrete adapter and UI behavior unchanged; this is a dependency-boundary change, not a feature rewrite.
