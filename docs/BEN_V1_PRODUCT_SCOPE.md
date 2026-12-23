# BENApp V1 — Product Scope Decision

Decision date: 2026-12-24  
Working branch: `ui/ben-design-system-v1`

## Product direction

BEN V1 is a location-centered social memory product. Its primary differentiator is BEN WORLD: a persistent 3D MapLibre experience that connects real places, memories, discovery, communities and place-based events.

Keep the existing BEN dark/turquoise design system and the five-item navigation:

`BEN | Harita | + | Mesajlar | Profil`

## Included in V1

- BEN WORLD 3D map, map pins, clusters, place search and place context.
- Location-linked memories: photo, video, music, text and location.
- Separate Story and permanent-memory lifecycles.
- Profiles, follows, comments, likes, saves, collections and Journal.
- Direct messages, in-app notifications and regional/community messaging.
- Moderation, privacy, reporting, blocking and account controls.
- XP, progression and badges that relate to V1 activities.
- Admin-managed World content and map-ad foundations, subject to their own operational acceptance gates.

## Deferred beyond V1

- Live broadcast discovery, host studio, live viewer and WebRTC streaming.
- Live chat, live gifts and creator earnings UI that exist only to support broadcasts.
- TURN/SFU provisioning and two-network live-stream acceptance.
- Live-specific progression counters and badges in the profile presentation.

## Safe implementation policy

- Do not expose a live-broadcast entry point from the home feed or the create composer.
- A legacy live notification must remain in notification history and open an explanatory detail state; it must not launch a live viewer.
- Live session, live chat, ICE, live-gift and creator-earnings API endpoints are server-disabled by default with HTTP 410 (`LIVE_FEATURE_DISABLED`); only an explicit future-release environment opt-in may enable them.
- Remove creator earnings from the V1 profile surface.
- Preserve direct messaging, ordinary notifications, regional messages and other Connect features.
- Keep the existing live implementation and historical data dormant for possible future reuse; do not delete database tables or historical records as part of this V1 scope change.
- Do not include live streaming, live gifts, TURN/SFU or creator payouts as V1 release blockers.
- Reconsider live only as a place-centered BEN WORLD capability, not as a general-purpose streaming clone.

## Acceptance

V1 scope is respected when users cannot discover or start a live broadcast from the app UI or by calling its API, live notifications do not open a broadcast, creator-only live earnings are not shown, normal messaging and notifications still work, and the existing BEN design system / 3D MapLibre navigation remain unchanged.
