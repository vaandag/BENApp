# BENApp V200 — First-party notification foundation

Branch: `ui/ben-design-system-v1`

## Goal

Keep notification ownership inside BENApp's PHP backend and database. No Firebase SDK, FCM credentials, OneSignal SDK, or third-party notification vendor is introduced by this version.

## Backend foundation

- Adds migration `009_first_party_notification_engine` and the `notification_devices` registry.
- Device registration is authenticated and limited to iOS/Android platforms.
- A device ID is an app-installation identifier, not an APNs/FCM token.
- Adds an incremental notification feed using an `after_id` cursor.
- Adds per-notification read and device unregister endpoints.
- Preserves existing notifications and unread-count APIs.
- API health version and Flutter app version are now 200.

## API

- `POST notifications/devices/register`: `{device_id, platform, label}`
- `POST notifications/devices/unregister`: `{device_id}`
- `GET notifications/feed?after_id=0&limit=30`
- `POST notifications/{id}/read`

All endpoints require the existing BEN bearer session. Device IDs are validated and scoped to the authenticated account.

## Important platform limitation

This is the first-party server-side notification foundation and in-app synchronization API. It does **not** yet wake an app that the operating system has suspended or terminated. iOS background remote notifications require APNs transport; Android background delivery requires an OS-supported push transport (commonly FCM, or a manufacturer-specific service). A persistent WebSocket is useful while an app is active but cannot guarantee delivery after iOS suspends the process. No claim of OS-level push delivery is made in V200.

## Next implementation steps

1. Add a stable per-installation ID and register/unregister it from Flutter login/logout lifecycle.
2. Replace full-list notification polling with cursor-based incremental sync and update the in-app unread badge.
3. Add foreground in-app banners and deep-link routing for notification types.
4. Add an optional self-hosted WebSocket gateway for active foreground sessions.
5. Decide separately how each platform will receive OS-level background notifications without transferring notification ownership to a vendor.

## Validation

The database migration and API changes must be run through the repository's PHP and Flutter CI workflow before device testing. Real iOS/Android background delivery is not part of this version.
