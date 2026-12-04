# BEN Platform — V333 Implementation Status

**Working branch:** `ui/ben-design-system-v1`  
**Verified commit:** `2dd2a274b00f31fde2926161eb1b05cc6574a9b3`  
**Quality run:** [GitHub Actions #47300793905](https://github.com/vaandag/BENApp/actions/runs/47300793905) — successful  
**Verification:** PHP syntax and configured backend behavior tests passed; Flutter Analyze passed; **91 Flutter tests passed**.  
**Builds:** APK/IPA workflows were not run; no build artifacts created.

## V333 — Trust account discoverability

- Added Trust-owned `user_privacy_settings` storage with an additive migration (`016_privacy_settings`).
- Added authenticated `GET /privacy/settings` and `POST /privacy/settings` operations.
- Added typed Trust repository methods and wired the preference into the Security & Privacy screen.
- Users can turn off “Aramada görün” without making their profile inaccessible to people who already know its address.
- Social search applies the preference for both signed-in and anonymous queries.
- Existing users without a settings row remain searchable by default, preserving current behavior.
- Added schema, search-privacy and client-adapter regression tests.

## Recent verified work

| Version | Domain | Verified result |
|---|---|---|
| V330 | Core / Memory / Connect | Shared cursor-page contract, Memory feed integration, API error codes and request correlation. |
| V331 | World | Testable MapLibre camera region resolver with debounce, de-duplication, stale-response rejection and retry. |
| V332 | Connect / Social | Full notification destination metadata, correct message conversation routing and exact comment/reply highlighting. |
| V333 | Trust / Social | Server-backed search-visibility preference, applied to actual user search results. |

## Domain estimates

The percentages below estimate completion of the native modularization scope. They are not test-coverage numbers and do not claim device/provider integration has been certified.

| Domain | Estimate | Remaining |
|---|---:|---|
| Identity | 95% | Recovery and complete account lifecycle journeys on devices. |
| Memories | 94% | Offline reconciliation, expiry, pin/deep-link lifecycle and device tests. |
| Social | 97% | Additional privacy regression and profile/moderation device journeys. |
| Connect | 96% | Production APNs/FCM delivery, device tokens/receipts and device deep-link checks. |
| Trust | 97% | Remaining privacy/account controls and complete moderation journeys on devices. |
| Media | 92% | Device-side upload/retry, permissions and orphan cleanup checks. |
| World | 88% | Physical-device camera, location, pin/cluster and lifecycle checks. |
| Economy | 90% | Wallet/gift error and balance-refresh journeys on devices. |
| Intelligence | 82% | Privacy expansion; recommendations/ranking remain future product scope. |

**Estimated native modularization progress: approximately 92%.** The remaining percentage is not a code-volume target; it consists primarily of explicit device validation and external delivery integration.

## Remaining work

1. World: physical iOS/Android regression for camera gestures, region changes, location jumps, pins/clusters and screen lifecycle.
2. Media: upload permission, retry/resume and orphan-file lifecycle checks on real devices.
3. Economy: wallet/gift failure feedback and balance refresh verification.
4. Trust: decide/implement any additional account privacy controls that are part of the BEN product policy; test moderation and account journeys on devices.
5. Connect: production APNs/FCM provider credentials, native device registration lifecycle, foreground/background delivery handlers and receipts if remote push is in release scope.
6. Run the quality-only workflow after each coherent module change.

## Guardrails

- Only `ui/ben-design-system-v1` is modified; `main` remains untouched.
- APK/IPA build and distribution remain user-started.
- Preserve the single MapLibre 3D map, map pins, five-tab navigation, Story/permanent-memory separation, Anı Ağacı and BEN create action.
- BEN Web/desktop are future clients, outside the current native Flutter module estimate.
