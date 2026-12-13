# BEN Platform — V369 implementation status

Branch: `ui/ben-design-system-v1`
Commit: `95905a12f274c48e20ee1e4549778e26c55b2055`

## Trust and live-reporting

- Live viewer includes a flag action that submits `target_type=live` and the current live ID through the existing Trust report service.
- The Trust dependency is wired into live viewer navigation from live discovery and notification deep links.
- Live-target reports are already supported by the backend moderation queue, including the live title and owner context.
- Added `test/trust_safety_actions_test.dart` to verify the live report action submits the correct target.

## Account deletion data cleanup

- Deletes live chat messages written by the account or attached to live rooms owned by it.
- Deletes live gifts where the account was sender/recipient or the live room belonged to it.
- Deletes device notification registrations, user privacy settings and password-recovery records.
- Deletes admin announcements authored by the account or targeted at it.
- Deletes notifications received by the account, produced by the account as actor, or targeting its user/memories/comments/live rooms.
- Removes moderation reports filed by the account or about its content; surviving reports have reviewer IDs anonymized if the deleted account was the reviewer.
- Account deletion regression test now checks these rows are removed while unrelated users' records remain.

## Previously completed release hardening

- V367: Public profile and user-search responses no longer expose wallet `coins` balances. Public XP/profile information remains available, and owner-only email behavior is preserved.
- V368: Live ICE configuration validates/de-duplicates TURN URLs, keeps STUN fallbacks, and creates one-hour account-scoped coturn REST credentials without exposing the shared secret.

## Verification

- Quality Gate #367: **passed** — PHP syntax, all backend behavior tests, Flutter Analyze and Flutter Tests.
- Run: https://github.com/vaandag/BENApp/actions/runs/49135991909

## Verified iPhone flows reported by the user

- Place search: entering “Galata Kulesi” opens the result tray; selecting it moves the map to the selected location.
- Tested notification tap opens its destination content.

These are the specific exercised flows, not a substitute for full device acceptance across all content types and devices.

## Notification delivery scope

- In-app notification list and unread badge currently refresh by foreground polling. The existing device registry stores installation metadata, but native APNs/FCM token registration and server-side push dispatch are not connected. The app does not yet guarantee remote push delivery while backgrounded or terminated. Before advertising push notifications, implement APNs/FCM delivery, token lifecycle, permission UX and device acceptance tests; otherwise describe notifications as in-app only for launch.

## Remaining release blockers

1. **Live relay:** configure a public/reachable coturn-compatible TURN service and PHP environment variables `BEN_TURN_URLS` and `BEN_TURN_SHARED_SECRET`; then test publisher and viewer on separate devices/networks. The CI validates credential generation, not relay reachability.
2. **Password recovery:** configure `BEN_RESEND_API_KEY` and `BEN_MAIL_FROM` using a verified sender. The API intentionally fails closed if mail is not configured.
3. **Legal/operator information:** privacy and terms are visibly marked as drafts and contain placeholders for legal operator name, contact/support, hosting/subprocessors/countries, retention periods, KVKK channel, effective dates, appeal contact and virtual-item/payment terms. These cannot be truthfully completed without the operator's actual details and legal review.
4. **Apple identity:** iOS Xcode project still has placeholder Bundle ID `com.example.mobile`; Android uses `com.ben.app`. Reserve/finalize the Apple Bundle ID before App Store submission. Changing it will create a different app identity for existing SideStore installs.
5. **Device acceptance:** complete real-device 3D map lifecycle/pin reconciliation, camera/photo/video/audio upload/retry, Trust moderation/reporting and live broadcast tests.
6. **Store distribution:** current CI creates an unsigned SideStore IPA and Android debug APK. Store submission needs valid Apple signing/App Store Connect setup and an Android release signing configuration/AAB.
7. **Production deployment:** V367–V369 backend code changes have not yet been deployed to the user's WSL server. Before deployment, back up the SQLite database and preserve media/storage and environment files.

APK/IPA creation and physical-device execution remain user-started.

## Latest work — 13 December 2026 (map, feed and iOS CI)

- Map search: short/invalid queries now invalidate any in-flight place-search request and clear the loading state. A late response from an older query cannot overwrite the current notice.
- Map projection: pin projection requests are invalidated when the layer is hidden, and in-flight projections are marked stale when a newer camera projection is requested. The visible high-zoom candidate budget was increased from 144 to 240 before screen-space clustering.
- Feed Story: tapping a Story avatar now uses the exact tapped account index. Added a regression widget test that taps the non-first account and verifies its Story content is opened.
- iOS IPA workflow: the previous run failed before Flutter iOS compilation. The hosted macOS 26 arm64 runner crashed inside `xcodebuild -version` with a Foundation `NSConcreteFileHandle` exception (exit 134). The workflow now selects the installed Xcode via `xcode-select`, queries the iPhoneOS SDK via `xcrun`, and retries the metadata query once. This is a workflow robustness change; the new version still requires an actual macOS runner run to verify.
- Quality Gate #439 passed before the subsequent projection-budget change. The latest projection update and iOS workflow change are awaiting their own CI verification; no new IPA build has been reported as successful.


## Latest continuation — 13 December 2026

- Notification routing now shares one canonical type map. Legacy `post`, `story` and `permanent_memory` destinations normalize to memories; `comment`, `new_comment`, `post_comment`, `comment_reply` and `comment_like` open the matching memory with its comments panel expanded. Like/comment aliases also use consistent notification icons.
- Added `test/notification_semantics_test.dart` for notification aliases, target normalization and comment-opening classification.
- The profile badge preview no longer shows illustrative static badge names. It reads the canonical progression response and displays actual XP, level, earned/total badge counts, level progress, and the real badge names/status returned by the backend.
- Added `ProgressionPreview` as a typed presentation model and `test/progression_preview_test.dart` for XP, level, earned-state, progress bounds and malformed response handling.
- iOS toolchain preflight no longer executes the previously crashing `xcodebuild -version` metadata command. It checks the selected Xcode directory, the presence of `xcodebuild`, and the iPhoneOS SDK reported by `xcrun`. This removes the known preflight crash path; it does **not** prove that a macOS IPA build succeeds.
- Quality Gate #449 passed after the notification changes: https://github.com/vaandag/BENApp/actions/runs/49149990105
- Quality Gate #450 passed after the iOS workflow preflight change: https://github.com/vaandag/BENApp/actions/runs/49150197615
- Quality Gate #454 passed on `8c4e3a61df4d95ce45a1d5f0ec7e6049014b34a4`: PHP syntax and backend tests, Flutter Analyze, and the complete Flutter test suite. Run: https://github.com/vaandag/BENApp/actions/runs/49150565208
- No unsigned IPA artifact has been built or verified by this work. The user retains control of manual APK/IPA builds and physical-device tests.


## Latest map cluster correction — 13 December 2026

- Cluster taps now calculate the camera target from the shortest wrapped longitude interval. Nearby memories on opposite sides of the international date line no longer average toward longitude zero.
- The same geographic bounds determine whether a cluster is effectively one location and should open its memory gallery directly.
- Added regression coverage for date-line coordinates, ordinary coordinates, invalid coordinates and same-location clusters.
- Quality Gate #458 passed on `d45cff5c5a69bec9a956affc647cd12e1517be84`: PHP syntax/backend tests, Flutter Analyze and the full Flutter test suite. Run: https://github.com/vaandag/BENApp/actions/runs/49151979063
