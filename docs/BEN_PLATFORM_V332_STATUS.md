# BEN Platform — V332 Implementation Status

**Working branch:** `ui/ben-design-system-v1`  
**Verified commit:** `3b458a38abc51afd1fd1d89df313aa33c88989fd`  
**Quality run:** [GitHub Actions #47300260881](https://github.com/vaandag/BENApp/actions/runs/47300260881) — successful  
**Quality result:** PHP behavior/syntax passed; Flutter Analyze passed; **90 Flutter tests passed**.  
**Build artifacts:** none created. APK/IPA remain user-started.

## V331 — World camera lifecycle

- Extracted 3D map region resolution from the MapLibre screen into the pure-Dart `WorldRegionResolver` domain service.
- Preserved the 650 ms camera-idle debounce and backend-compatible 0.01-degree coordinate buckets.
- Older asynchronous region responses are ignored after a newer camera destination.
- Invalid coordinates are rejected, failed lookups can be retried, and disposal cancels pending work.
- Added five regression tests for rapid movement, duplicate-region suppression, late responses, invalid coordinates/disposal and retry.
- The MapLibre 3D engine, primary pins, 5-tab navigation and camera interaction surface were not replaced.

## V332 — Connect and Social notification destinations

- Incremental notification feed now returns `target_type`, `target_id`, `actor_user_id` and `target_comment_id`, not only notification text.
- New direct-message notifications persist the sender as the conversation target and actor.
- Comment, reply and comment-like notifications persist the exact comment ID.
- Added additive Connect migration `015_notification_comment_targets`; existing migration IDs and public route paths are preserved.
- The initial inbox list and incremental feed now carry the same destination fields.
- Notification taps route to the correct memory/conversation. Comment notifications open the comment list, bring the correct thread forward and highlight the exact notified comment.
- Added backend regression coverage for message destinations, comment/reply/comment-like targets, schema migration order and cursor-feed metadata.

## Domain progress estimate

These are scope-based engineering estimates for native modularization, not code coverage and not certification of all device/provider integrations.

| Domain | Current estimate | Verified status | Remaining |
|---|---:|---|---|
| Identity | 95% | Auth/session boundary, composition root, account deletion and token handling are routed through Identity. | Recovery and full account lifecycle device journeys. |
| Memories | 94% | Remote contract/adapter, local drafts separated, shared cursor paging and memory deep links. | Offline reconciliation, expiry, pin lifecycle and device validation. |
| Social | 96% | Profiles, follow, search, progression, comments, replies, reactions and exact comment notification targets. | Broader privacy regression and device profile/moderation journeys. |
| Connect | 96% | Messages, notification list/read/count/feed, destination metadata, exact comment focus, live chat/signaling, regional chat and announcements. | Production APNs/FCM delivery and receipts; device delivery/deep-link checks. |
| Trust | 95% | Reports, block/unblock, blocked-user list, admin verification and moderation. | Explicit server-backed privacy preference controls and full device verification. |
| Media | 92% | Media repository, protected delivery, shared multipart transport and typed network diagnostics. | Device upload/retry, permissions and orphan-cleanup regression. |
| World | 88% | 3D MapLibre is the only map; region resolution is extracted and covered by regression tests. | Physical-device camera, location jump, pin/cluster reconciliation and lifecycle checks. |
| Economy | 90% | Coin transfers and live gifts use the Economy boundary. | Wallet/gift failure UX and device verification. |
| Intelligence | 82% | Search orchestration combines Social and Memory and filters the current user. | Privacy filtering expansion; ranking/personalization is future product scope. |

**Estimated native modularization progress: approximately 92%.** The increase from the V328 91% baseline reflects the new shared contracts, World lifecycle extraction and Connect destination hardening. This is not the completion percentage of every possible BEN Platform capability.

## Remaining work before calling the native modules complete

1. **Trust:** decide and implement explicit server-backed profile/privacy preferences; extend authorization and search filtering consistently, then add tests.
2. **World:** physical iOS/Android checks for camera gestures, region changes, current-location jumps, pin/cluster rendering and screen lifecycle.
3. **Media:** device-side upload permission, retry/resume and orphan cleanup checks.
4. **Economy:** validate wallet/gift failure and balance-refresh flows on devices.
5. **Connect:** integrate production APNs/FCM credentials, native registration lifecycle, foreground/background handlers and delivery receipts if remote push is in the release scope.
6. Run the quality-only gate after each coherent change set.

## Scope boundaries

- APK/IPA build and distribution remain user-started and were not run.
- BEN Web and desktop are future clients, not defects in this Flutter milestone.
- Keep MapLibre 3D as the single map experience; do not restore the 2D map or replace the map engine.
- Keep `main` untouched; continue only on `ui/ben-design-system-v1`.
