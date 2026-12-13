# BEN Platform — V368 implementation status

Branch: `ui/ben-design-system-v1`
Commit: `7c3b0243cf23cd81a1b9eea1e072e5d91e25b0c6`

## Public profile privacy (V367)

- Removed virtual wallet `coins` from public profile and user-search responses.
- Owner-only email behavior is preserved; public XP and relationship/profile fields remain available.
- Regression test is included in the Quality Gate.

## Live streaming ICE configuration (V368)

- Extracted the `/live/ice-servers` response builder into `ben_live_ice_server_configuration()`.
- Keeps the public Google and Cloudflare STUN fallbacks.
- Accepts comma-separated `turn:` and `turns:` relay URLs, validates syntax and port ranges, and removes duplicates.
- Issues coturn REST credentials with `expiresAt:userId` usernames and an HMAC-SHA1 credential valid for one hour.
- The shared TURN secret is never returned to the mobile client.
- Missing secret, missing URL list or invalid relay URLs safely produce STUN-only mode and `turn_available=false`.
- Added `backend/tests/live_ice_config_test.php` covering URL validation, duplicates, credential signature/expiry, missing config, invalid user IDs and secret non-disclosure.

## Verification

- Quality Gate #352: **passed** — PHP syntax, backend behavior suite, Flutter Analyze and Flutter Tests.
- Run: https://github.com/vaandag/BENApp/actions/runs/49134487042

## User-reported iPhone checks

- Place search: “Galata Kulesi” opens the bottom result tray and selecting the place moves the map to it.
- Tested notification taps open their destination content.

These manual checks cover the exercised flows only, not every device or notification type.

## Store-build checks

- Android `targetSdk=36`, matching Google Play's current Android 16 (API 36) new-app requirement.
- iOS deployment target is 15.5. Camera, microphone, photo-library and location usage descriptions are present; Android camera, microphone, location and internet permissions are declared.
- The iOS project still uses the placeholder bundle identifier `com.example.mobile`; Android uses `com.ben.app`. Select and reserve the final Apple bundle identifier before App Store submission. It has intentionally not been changed while the SideStore test identity is still in use.
- The manual iOS workflow now checks Xcode 26+ and the iOS 26 SDK before building. This guards the Apple SDK upload requirement; it does not add App Store signing.

## Remaining release dependencies

1. Configure a publicly reachable coturn-compatible TURN service and set `BEN_TURN_URLS` plus `BEN_TURN_SHARED_SECRET` in the PHP production environment. Then test a host and viewer on two separate devices and networks. The unit test validates credential generation, not relay reachability.
2. Configure `BEN_RESEND_API_KEY` and `BEN_MAIL_FROM` using a verified sender before enabling password recovery in production.
3. Finish device acceptance for 3D map lifecycle/pin reconciliation, photo/video/audio upload retry, moderation and live broadcast.
4. Prepare store-signed artifacts: current iOS CI produces an unsigned SideStore IPA; current Android CI produces a debug APK, not a Play Store AAB.
5. Deploy V367/V368 backend changes to production after code freeze, preserving the existing SQLite database and media directories.

APK/IPA creation and physical-device execution remain user-started.