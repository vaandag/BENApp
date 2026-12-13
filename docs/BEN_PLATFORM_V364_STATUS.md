# BEN Platform — V364 implementation status

Branch: `ui/ben-design-system-v1`

## Implemented in V364

### Map place search and region discovery
- Search remains directly below the BEN header on the 3D MapLibre map.
- Search results retain the provider's validated geographic bounding box when available.
- Selecting a city or district keeps the actual searched area as the discovery scope; the bottom discovery shelf displays the whole-area count and up to eight preview memories.
- “Tümünü gör” opens a gallery queried against the selected area's bounds, not merely the current visible map rectangle.
- The gallery loads 100 records per page and continues as the user advances. The map pin layer remains viewport-scoped and capped at 300 records for 3D performance.
- Place types without a provider bounding box fall back to the current visible map viewport.
- Invalid place extents are ignored without rejecting an otherwise valid search result.
- Density queries increase their cell size when necessary instead of dropping sparse cells at the result limit. The server still applies the same expiry, coordinate, privacy, follow and bilateral block filters to both counts and cells.

### Notification destination behavior
- Memory notification destination parsing accepts the canonical target fields and known legacy aliases.
- Memory/post/story target types are normalized before routing.
- Destination lookup checks the current in-memory feed, then the server repository, then the local repository.
- Comment, reply and comment-like notifications preserve exact comment focus.
- Opening a notification starts its destination without waiting for the read-status API call; the optimistic read write still restores unread state if the request fails.

## Previously implemented and retained

- V363 email password recovery is implemented in Flutter and PHP.
- Music memories support file selection, retry-safe upload and protected playback.
- The main navigation and single active MapLibre 3D experience remain unchanged.

## Deployment and verification boundaries

- PHP changes in `backend/modules/world/region_service.php` and `backend/modules/memories/map_discovery.php` must be deployed to the production PHP API separately from the GitHub push.
- The Resend sender/API key, TURN credentials, APNs/FCM project and production storage/backups remain external configuration tasks.
- The V363–V364 changes were pushed to the branch. This status does not claim a passing quality workflow; the latest recorded successful quality gate in the migration plan is V362.
- APK/IPA generation, Flutter tests, physical-device map/notification checks and production verification remain user-started.
