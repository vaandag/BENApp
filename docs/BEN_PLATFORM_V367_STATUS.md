# BEN Platform — V367 implementation status

Branch: `ui/ben-design-system-v1`
Commit: `1f4d4759d34cc58496d58583f7ff0388001d33ca`

## Public profile privacy

- Removed `coins` from the public `GET /users/{id}` response.
- Removed `coins` from authenticated and anonymous `GET /users?q=...` search results.
- Public XP, username, avatar, bio and relationship counts remain unchanged.
- The signed-in user's wallet balance remains available through authenticated identity/session responses; it is not displayed in public profile or search payloads.
- Owner-only email behavior on `GET /users/{id}` is preserved.
- Added `backend/tests/social_profile_privacy_test.php` and registered it in the Quality Gate.

## Verification

- Quality Gate #344: **passed** — PHP syntax, backend behavior suite, Flutter Analyze and Flutter Tests.
- Run: https://github.com/vaandag/BENApp/actions/runs/49133939420

## User-reported iPhone checks

- Place search: entering “Galata Kulesi” opens the result tray; selecting it moves the map to that place.
- Notification deep links: tapping the tested notification opens its destination content.

These checks cover the tested flows only; they are not a substitute for a complete device acceptance matrix.

## Remaining release dependencies

1. Confirm production TURN configuration with `BEN_TURN_URLS` and `BEN_TURN_SHARED_SECRET`, then verify a host and viewer on separate networks/devices. Without TURN, the API returns public STUN only; some network pairs will not establish a WebRTC media path.
2. Configure `BEN_RESEND_API_KEY` and `BEN_MAIL_FROM` using a verified sender before enabling password recovery in production.
3. Finish device tests for map lifecycle/pin reconciliation, photo/video/audio upload retry, moderation and live broadcast.
4. Build store-ready signed artifacts. The current CI iOS artifact is an unsigned SideStore IPA; Android CI currently emits a debug APK, not a Play Store AAB.
5. Deploy the V367 backend changes to production after the code freeze, preserving the existing SQLite database and media directories.

APK/IPA creation and physical-device execution remain user-started.