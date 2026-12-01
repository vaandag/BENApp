# BENApp V207 — Release Candidate

This branch contains a release-candidate pass focused on startup branding, memory actions, owner authorization, and cross-platform launch assets. The primary BEN World 3D MapLibre screen and five-tab navigation remain unchanged.

## Included
- Full-screen branded Flutter splash with the BEN mark, brand line, and animated progress.
- iOS launch artwork configured to fill the native launch canvas.
- Android 12+ launch theme uses the transparent BEN mark on the branded dark background; Android 11 and earlier use the full-screen launch artwork. The Android 12 system splash itself remains OS-sized by design.
- Memory edit API with authenticated owner checks; only title, body, privacy, and tags are editable. Existing media, coordinates, Story type, and expiry are preserved.
- New edit form for both server memories and local drafts.
- Owner-only edit/delete actions in the shared memory viewer, with delete confirmation and server success required before dismissing the memory.
- Like/save actions use the authenticated server response for published memories; they no longer send a guessed user ID or silently display success after an API failure.
- Feed, profile, and 3D map all open the same memory viewer and pass through refresh/delete callbacks.
- Memory deletion also clears reactions attached to its comments to avoid orphaned comment likes.
- A PHP test covers edit persistence, immutable media fields, validation, and non-owner rejection.

## Automated verification
The release workflow runs:
- PHP syntax and backend tests, including memory edit ownership
- `flutter analyze --no-fatal-infos`
- `flutter test`

## Local sync and checks
```powershell
cd D:\BENApp\mobile
git fetch origin
git switch release/v207-candidate
git pull --ff-only origin release/v207-candidate
flutter pub get
flutter analyze
flutter test
```

## iOS IPA
Run the GitHub Actions workflow **BENApp CI and iOS IPA Build** manually from this branch. Choose `release/v207-candidate`, enter/confirm the public HTTPS BEN API URL ending in `/api`, and download the unsigned IPA artifact after the test job passes.

## Release gate
Automated checks do not replace final device checks. Before public release, verify fresh install and upgrade paths on a physical iPhone and Android device, native-to-Flutter splash handoff, login/session restore, remote photo/video playback, post create/edit/delete, comments/replies, likes/saves, Story expiry, privacy access, notifications, and 3D map pin interactions.

## Rollback
The V206 baseline remains on `ui/ben-design-system-v1` at `859ec3dd74e26f3c8ac88e30c19d9f3bb4d07266`. This candidate is isolated on `release/v207-candidate`.
