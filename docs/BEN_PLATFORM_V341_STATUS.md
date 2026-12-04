# BEN Platform — V341 implementation status

**Working branch:** `ui/ben-design-system-v1`  
**V340 commit:** [348f112](https://github.com/vaandag/BENApp/commit/348f11293bafd541d5e0f5afbee8714f4ef23659)  
**V341 commit:** [98c05c1](https://github.com/vaandag/BENApp/commit/98c05c19ff279d2aaece2be3b17fa8da3eefcd02)

## Completed in this increment

### Media boundary
- Removed the remaining screen-owned `ApiClient` dependency from Explore → memory map detail.
- Protected network video playback now receives its URI and authorization headers through `MediaRepositoryContract.resolveProtectedMedia`.
- Removed the unused `ApiClient` dependency from the deprecated FlutterMap screen.
- Home feed/story previews and 3D World/map cards had already moved to the Media contract in V338.

### Connect boundary
- Removed generic `get/post/delete` methods from `ConnectRepositoryContract`.
- Removed the generic passthrough implementation from `ApiConnectRepository`.
- Removed the passthrough-only test; the remaining tests assert explicit notification, messaging and live-session operations.
- This prevents presentation code from introducing arbitrary Connect endpoint strings through the domain contract.

### Map invariant
- Corrected the legacy 2D map's documentation: it is deprecated and not used by the active five-tab navigation.
- The active map remains the single MapLibre 3D surface created by `MainScreen`.

## Verification boundary

- V339 quality gate #122 passed before these V340/V341 commits: PHP behavior checks, Flutter Analyze and Flutter tests passed.
- V340/V341 are new code changes and still require the branch quality gate to complete before being called verified.
- No APK or IPA workflow was started by this work.
- Device-only validation remains with the app owner: MapLibre camera/location/pin lifecycle, media permission and upload-resume behavior, production push delivery, and Economy balance refresh/double-submit behavior.

## Open release dependencies

1. Production APNs/FCM credentials and native configuration are not present in this repository; in-app notification inbox/deep links are implemented, but remote push delivery cannot be certified from repository tests alone.
2. TURN relay provisioning and production environment variables are deployment-owned; live WebRTC traversal cannot be guaranteed without them.
3. Physical iOS/Android validation is still required for World, Media, Connect and Economy.
4. BEN Web/desktop and recommendation/ranking expansion remain future-client/product scope, not a native Flutter module completion claim.

## Guardrails

- Only `ui/ben-design-system-v1` is modified; `main` is untouched.
- Keep MapLibre 3D as the only active map.
- Preserve BEN | Harita | + | Mesajlar | Profil, Story/permanent-memory separation, Anı Ağacı and the turquoise create action.
- APK/IPA builds remain user-started.
