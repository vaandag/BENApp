# BEN Platform — V330 Implementation Status

**Working branch:** `ui/ben-design-system-v1`  
**Base:** V329, commit `5ac99fd3bd518ab7977f76ba17965f0f46f7b82f`  
**V329 quality run:** [GitHub Actions #47293005835](https://github.com/vaandag/BENApp/actions/runs/47293005835) — successful  
**V330 quality run:** pending  
**Build artifacts:** intentionally not produced; APK/IPA remain user-started.

## V330 implementation

- Added a shared immutable `CursorPage<T>` contract with cursor validation, immutable page items and a common `hasMore` indicator.
- Exposed Memory pagination as `listPage` and connected the BEN/Following feed initial load, refresh and load-more paths to that contract. Legacy `list` remains available for screens that still need a flat list.
- Moved the Connect notification feed onto the shared cursor-page envelope while preserving existing `items`, `next_cursor` and `unread_count` response fields.
- Preserved API error codes from PHP responses and made the request correlation ID first-class on typed exceptions. JSON and multipart failures carry the originating request ID.
- Added regression tests for the shared page contract, Memory pagination, Connect notification paging, API error codes and request correlation.

## Verified domain baseline

The V328 percentages below are estimates for native-client modularization, not test coverage or a declaration that the complete BEN Platform product is ready.

| Domain | V328 estimate | V330 status | Real remaining work |
|---|---:|---|---|
| Identity | 95% | Contract, AuthService adapter, composition-root registration and account deletion route exist. | Recovery and account lifecycle device journeys. |
| Memories | 92% | Repository contract and adapter; feed now uses shared pagination; drafts remain separate. | Offline reconciliation, expiry, pins/deep-links and physical-device checks. |
| Social | 95% | Profile, follow, search, comments/replies, reactions and progression route through Social. | Broader privacy regression and physical-device profile/moderation journeys. |
| Connect | 90% | Messages, notifications, live chat/signaling, regional chat, admin announcements and incremental notification feed use Connect. | APNs/FCM delivery and receipts; on-device deep-link journeys. |
| Trust | 95% | Reporting, blocks, admin checks and moderation route through Trust. | Full on-device privacy and moderation checks. |
| Media | 92% | Uploads use Media; protected delivery and shared multipart transport are present. | Device upload/retry and orphan cleanup checks. |
| World | 85% | World owns region/room operations; MapLibre 3D is the only map. | Camera lifecycle, pin reconciliation, region changes and location-jump checks on devices. |
| Economy | 90% | Coin transfers and live gifts route through Economy. | Wallet/gift failure UX and device verification. |
| Intelligence | 82% | Discovery service combines Social and Memory search and filters the current user. | Privacy expansion; ranking/personalization is future product scope. |

V328's overall native modularization estimate was 91%. This is not a whole-platform completion score. V330 adds common pagination and diagnostic contracts; re-estimate only after the V330 quality gate passes.

## Native completion blockers

1. Physical-device regression: 3D camera/pin lifecycle, location jumps, notification deep links, Media retries and Trust/Privacy user journeys.
2. Remote push, if in release scope: production APNs/FCM credentials, native token registration lifecycle, background/foreground handling and delivery receipts.
3. Remaining direct transport usage in presentation code: find and migrate any newly identified calls through injected domain repositories.
4. Run and pass the V330 quality-only workflow.

## Explicitly outside this milestone

- BEN Web and desktop are future clients; they are not incomplete Flutter modules.
- APK/IPA creation and distribution remain user-started and are not part of this work.
- Keep MapLibre 3D as the single map experience. Do not bring back the 2D map, replace the map engine, split into microservices or replace the database as part of this milestone.
