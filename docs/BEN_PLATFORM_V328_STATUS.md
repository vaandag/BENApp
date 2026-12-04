# BEN Platform — V328 Implementation Status

**Working branch:** `ui/ben-design-system-v1`  
**Verified commit:** `711ca12278dd42e594eb7341d15037045af6af12`  
**Quality run:** [GitHub Actions #47291757767](https://github.com/vaandag/BENApp/actions/runs/47291757767) — successful  
**Build artifacts:** intentionally not produced; APK/IPA remain a user-started workflow.

## Verification

The V328 quality-only workflow completed successfully:

- PHP syntax and backend behavior suite: passed.
- Flutter static analysis: passed with the repository's existing informational/deprecation notices allowed.
- Flutter tests: 74 passed.
- The test suite covers typed Identity, Memory, Social, Connect, Trust, Media, World and Economy adapters, as well as notification and Story behavior.
- The upload path was corrected to use the same injected HTTP client as JSON API calls. Avatar and memory-media multipart tests now pass through the shared transport.

## Domain progress

The percentages below are engineering estimates for the current native-client modularization scope, not code-coverage percentages. They consider contract definition, adapter implementation, composition-root injection, UI consumption and automated verification.

| Domain | Estimated completion | Current state | Remaining work |
|---|---:|---|---|
| Identity | 95% | Identity contract and AuthService adapter are in the composition root; account deletion is routed through Identity and clears local session state; tests pass. | Complete end-to-end checks for recovery and account lifecycle edge cases. |
| Memories | 92% | Memory contract and PHP adapter own reads, writes, edits, likes, saves and deletion; local drafts remain separate; upload uses Media; Story, viewer, profile, timeline and map routes receive repositories. | Device checks for offline reconciliation, expiry and pin/deep-link lifecycle. |
| Social | 95% | Profile, follow, search, comments/replies, comment reactions and progression use Social; profile changes and comment flows have adapter tests. | Broaden privacy regression coverage across account states and blocked relationships. |
| Connect | 90% | Messages, notifications, unread counts, live chat/signaling, regional chat and admin announcements use named Connect operations; client adapter tests pass. | APNs/FCM delivery and delivery receipts are not yet wired to a production push provider. |
| Trust | 95% | Reporting, block/unblock, blocked-user lists, admin verification and moderation actions use Trust; fail-closed admin behavior is retained. | Complete device-level moderation and privacy-preference journeys. |
| Media | 92% | Avatar and memory-media uploads use Media; protected media access and lifecycle are modular; multipart tests pass through the injected transport. | Complete device-side upload/retry and orphan-cleanup regression checks. |
| World | 85% | World owns region resolution and regional-room creation; the 3D MapLibre screen is the primary map surface; Community and map routes receive World. | Test camera idle, region changes, pin reconciliation and location jumps on physical iOS/Android devices. |
| Economy | 90% | Coin transfer and live gifts use Economy; the live chat panel sends gifts through Economy and chat through Connect. | Complete user-facing wallet/gift failure journeys and device verification. |
| Intelligence | 82% | DiscoverySearchService combines Social and Memory results, filters the current user and is consumed by Global Search. | Recommendations, ranking and personalization remain a later capability, not an unfinished search bug. |

**Estimated native modularization progress: 91%.** This is a scope-based planning estimate across the nine domains above; it is not a statement that every future BEN Platform capability is complete.

## Remaining work before calling the native foundation complete

1. Finish shared pagination, error normalization and request-correlation conventions.
2. Add physical-device verification for 3D camera lifecycle, pins, region changes, media upload/retry, and notification deep links.
3. Connect production APNs/FCM credentials and native delivery handling if remote push delivery is part of the release scope. In-app notification routing and unread state are implemented; external push delivery is a separate remaining integration.
4. Run the full quality-only workflow after any further changes.

## Explicitly outside this native-client milestone

BEN Web and desktop are additional clients of the shared platform. They remain future Stage 5 work and should not be counted as defects in the current Flutter modularization milestone.

## Build workflow

The quality workflow runs PHP tests, Flutter analysis and Flutter tests only. It does not create APK or IPA artifacts. The existing build workflow remains manual/user-started.
