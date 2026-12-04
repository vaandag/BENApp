# BEN Platform — V335 Implementation Status

**Working branch:** `ui/ben-design-system-v1`  
**Verified commit:** `b7242c24be7d36985f8d80aa888031b1ddf03416`  
**Quality run:** [GitHub Actions #47303416746](https://github.com/vaandag/BENApp/actions/runs/47303416746) — successful  
**Verification:** PHP syntax/backend behavior tests passed; Flutter Analyze passed; **95 Flutter tests passed**.  
**Builds:** APK/IPA workflows were not run; no build artifacts were produced.

## V335 — Retry-safe Memory media uploads

- Added optional `idempotencyKey` to the shared multipart upload method and Media repository contract.
- Memory photo, audio and video uploads use the local Memory ID as their stable upload key.
- The request sends `X-Upload-Id`; the server hashes the key with the authenticated user ID and file extension to build a deterministic private filename.
- If a retry reaches an already existing file, the server compares size, SHA-256 and detected MIME. Exact content returns the same media URL; a different content payload with the same key receives HTTP 409 `UPLOAD_ID_CONFLICT`.
- Old clients that omit the header preserve their random filename behavior and existing public API route.
- Added client multipart-header tests and backend deterministic-filename/input-validation tests.

The first V335 quality attempt exposed a malformed `ApiClient` source splice caused by replacement-string interpolation. The source was rebuilt from the verified V334 file, the idempotency change was applied with a safe insertion, and the follow-up quality run passed. The verified commit is the follow-up commit above.

## Recent verified module work

| Version | Domain | Result |
|---|---|---|
| V330 | Core / Memory / Connect | Shared cursor paging, Memory feed integration, typed API errors and request correlation. |
| V331 | World | Testable 3D map camera-region resolver with debounce, de-duplication, stale-response rejection and retry. |
| V332 | Connect / Social | Full notification destination metadata, correct conversation routing and exact comment/reply highlight. |
| V333 | Trust / Social | Server-backed search visibility preference enforced by both authenticated and anonymous search. |
| V334 | Memory / Identity | Per-account offline Memory queue, owner-verified legacy migration and account-switch protection. |
| V335 | Media / Memory | Retry-safe media upload IDs and same-content verification on the server. |

## Native modularization estimates

These are scope-based engineering estimates, not coverage numbers and not physical-device certification.

| Domain | Estimate | Remaining |
|---|---:|---|
| Identity | 95% | Recovery and full account-lifecycle device journeys. |
| Memories | 96% | Offline edge cases, expiry, pin/deep-link lifecycle and device validation. |
| Social | 97% | Broader privacy regression and profile/moderation device journeys. |
| Connect | 96% | Production APNs/FCM delivery, device token lifecycle, receipts and deep-link device checks. |
| Trust | 97% | Remaining account controls and on-device privacy/moderation verification. |
| Media | 95% | Device permissions, retry/resume UI and orphan cleanup on real devices. |
| World | 88% | Physical-device camera, location, pin/cluster and lifecycle checks. |
| Economy | 90% | Wallet/gift failure UX and balance-refresh checks on devices. |
| Intelligence | 82% | Privacy expansion; recommendations/ranking remain future product scope. |

**Estimated native modularization progress: approximately 94%.** The code-level Media retry contract is now covered. The estimate still excludes device and third-party provider work that cannot be validated in GitHub Actions.

## Remaining completion gates

1. **World:** test 3D camera gestures, region changes, location jumps, pins/clusters and lifecycle on physical iOS/Android devices.
2. **Media:** verify photo/audio/video permission prompts, upload interruptions, resume/retry and orphan-file cleanup on devices.
3. **Economy:** test wallet and live-gift error feedback, duplicate submission protection and balance refresh on devices.
4. **Trust / Identity:** test recovery, logout/account switching, privacy and moderation journeys on devices.
5. **Connect:** configure production APNs/FCM credentials, native registration lifecycle, foreground/background handlers and delivery receipts if remote push is in the release scope.
6. Continue code-level transport-boundary review; rerun the quality-only gate after each coherent change.

## Guardrails

- Only `ui/ben-design-system-v1` is modified; `main` remains untouched.
- APK/IPA build and distribution remain user-started.
- Keep MapLibre 3D as the only map; preserve pins, the five-tab navigation, Story/permanent-memory separation, Anı Ağacı and BEN create action.
- BEN Web/desktop remain future clients outside this native Flutter milestone.
