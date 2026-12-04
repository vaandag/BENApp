# BEN Platform — V337 Implementation Status

**Working branch:** `ui/ben-design-system-v1`  
**Verified code commit:** `86433658ea7064fbb0fd2c879210552f890df627`  
**Quality run:** [GitHub Actions #47313487198](https://github.com/vaandag/BENApp/actions/runs/47313487198) — successful  
**Verification:** PHP syntax and configured backend behavior tests passed; Flutter Analyze passed; **101 Flutter tests passed**.  
**Builds:** APK/IPA workflows were not run; no build artifacts were produced.

## V337 — Media-owned protected URL resolution

The Media contract now exposes a `ProtectedMediaRequest` containing a URI and authentication headers. The API adapter resolves stored media paths against BEN's configured API origin and attaches the current authorization headers. UI widgets no longer need to use `ApiClient` solely to resolve protected media paths in the following flows:

- Profile memory covers, route cards and map-pin cards.
- Public profile and user-search memory thumbnails.
- Global-search thumbnails.
- Memory fullscreen/detail viewing, including remote photo, video and audio sources.
- Timeline memory detail navigation.

The Media dependency is injected through the relevant navigation routes, including Explore → Timeline. Existing API routes and stored media URL shapes remain unchanged.

A regression test verifies that a stored URL with an untrusted host is resolved against BEN's configured API origin and uses the current authorization token. Story-viewer widget setup was updated for the new Media dependency.

**Boundary still being migrated:** Home feed/story media previews and some 3D World/map cards retain their existing `ApiClient` dependency for other presentation-level media operations. V337 does not claim that all direct transport use has been removed from every feature screen; this remains an explicit follow-up in the migration plan.

## Recent verified module work

| Version | Domain | Result |
|---|---|---|
| V330 | Core / Memory / Connect | Shared cursor paging, Memory feed integration, typed API errors and request correlation. |
| V331 | World | Testable MapLibre camera-region resolver with debounce, de-duplication, stale-response rejection and retry. |
| V332 | Connect / Social | Notification destination metadata, correct conversation routing and exact comment/reply highlighting. |
| V333 | Trust / Social | Server-backed search visibility preference enforced by authenticated and anonymous search. |
| V334 | Memory / Identity | Per-account offline Memory queue, owner-verified legacy migration and account-switch protection. |
| V335 | Media / Memory | Retry-safe media upload IDs and same-content verification on the server. |
| V336 | Social / Connect | Exact notification reply focus ordering, including nested reply ancestry. |
| V337 | Media / Profile / Search / Memories | Media-owned protected URL resolution and UI dependency injection for profile, search, detail and timeline paths. |

## Native modularization estimates

These remain the V335 scope-based engineering estimates; V337's code-boundary improvement does not certify device permissions, upload recovery or native provider behavior. They are not test-coverage percentages or physical-device certification.

| Domain | Estimate | Remaining |
|---|---:|---|
| Identity | 95% | Recovery and full account-lifecycle device journeys. |
| Memories | 96% | Offline edge cases, expiry, pin/deep-link lifecycle and device validation. |
| Social | 97% | Broader privacy regression and profile/moderation device journeys. |
| Connect | 96% | Production APNs/FCM delivery, device token lifecycle, receipts and deep-link device checks. |
| Trust | 97% | Remaining account controls and on-device privacy/moderation verification. |
| Media | 95% | Device permissions, retry/resume UI and orphan cleanup on real devices; remaining Home/World preview transport extraction. |
| World | 88% | Physical-device camera, location, pin/cluster and lifecycle checks. |
| Economy | 90% | Wallet/gift failure UX and balance-refresh checks on devices. |
| Intelligence | 82% | Privacy expansion; recommendations/ranking remain future product scope. |

**Estimated native modularization progress: approximately 94%.** This is a scope estimate, not a measure of tests passed or overall product readiness.

## Remaining completion gates

1. **World:** test 3D camera gestures, region changes, location jumps, pins/clusters and lifecycle on physical iOS/Android devices.
2. **Media:** verify photo/audio/video permission prompts, upload interruptions, resume/retry and orphan-file cleanup on devices; complete the remaining Home/World presentation transport extraction.
3. **Economy:** test wallet and live-gift error feedback, duplicate submission protection and balance refresh on devices.
4. **Trust / Identity:** test recovery, logout/account switching, privacy and moderation journeys on devices.
5. **Connect:** configure production APNs/FCM credentials, native registration lifecycle, foreground/background handlers and delivery receipts if remote push is in the release scope.
6. Continue the code-level transport-boundary review and run the quality-only gate after each coherent change.

## Guardrails

- Only `ui/ben-design-system-v1` is modified; `main` remains untouched.
- APK/IPA build and distribution remain user-started.
- Keep MapLibre 3D as the only map; preserve pins, the five-tab navigation, Story/permanent-memory separation, Anı Ağacı and BEN create action.
- BEN Web/desktop remain future clients outside this native Flutter milestone.
