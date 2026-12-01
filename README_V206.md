# BENApp V206 — 3D Profile Map Preview

- The profile map preview now reuses a PNG snapshot from the app's existing primary MapLibre 3D map.
- No second MapLibre native view is created inside the profile. This keeps the iOS platform-view lifecycle unchanged.
- The snapshot includes the same dark 3D city style, extruded buildings, and visible BEN memory annotations as the main map.
- The existing 2D preview remains as a fallback until the user opens the primary 3D map for the first time in that app session.
- The profile CTA still opens the one primary 3D map; the main map itself is not changed.
- Snapshot updates are scheduled after the 3D map finishes loading and when the camera becomes idle.

## Dependency
MapLibre GL is pinned to `^0.28.1` for the cross-platform `takeSnapshot()` API and its iOS snapshot fixes. Run `flutter pub get` after pulling so `pubspec.lock` resolves to the supported version.

## Local verification
```powershell
cd D:\BENApp\mobile
git fetch origin
git switch ui/ben-design-system-v1
git pull --ff-only origin ui/ben-design-system-v1
flutter pub get
flutter analyze
flutter test
```

## Rollback
The V205 baseline is commit `58fd314cc0ec7fc2438eefe4f58e43270163d63b`. The V206 experiment is isolated to the profile preview, its snapshot handoff, and the MapLibre dependency. Revert the V206 commits in reverse order to return to V205 without changing the 3D map experience.
