# BEN Platform — V363 implementation status

Branch: `ui/ben-design-system-v1`

## Completed in this increment

- Added Identity password recovery request and completion endpoints.
- Recovery codes are eight digits, stored only as password hashes, expire after 15 minutes and permit at most five invalid attempts.
- Request and completion endpoints are rate-limited by hashed IP/email buckets.
- Unknown email addresses receive the same accepted response, avoiding account enumeration.
- Successful recovery updates the password, consumes the one-time code and revokes all existing account sessions.
- Added a BEN-styled Flutter recovery screen and the `Şifremi unuttum` entry point to login.
- Added the `017_password_recovery` schema migration and a backend behavior test.
- Added the password-recovery behavior test to the GitHub quality workflow.
- Added deployment notes for the mail provider configuration.

## Existing capabilities confirmed during source review

- Music memories already have a complete source-code path for selecting an audio file, creating a Memory record, retry-safe upload, protected playback, seeking and pause/resume. Supported backend audio types include MP3, M4A, AAC, WAV, OGG and FLAC. Do not treat music memory as a missing module based on the older V214 audit.
- The five-tab navigation and primary MapLibre 3D surface remain the active application structure.
- Notification inbox and in-app destination routing are present; notification comments can route to and focus the exact comment.

## External configuration still required

- Set `BEN_RESEND_API_KEY` and `BEN_MAIL_FROM` in the PHP hosting environment; use a sender domain verified with Resend. Do not commit the key or put it in Flutter.
- Native remote push (APNs/FCM) is not implemented by the in-app notification polling. It needs the app's Firebase/APNs project, native platform configuration and delivery credentials.
- Reliable WebRTC across restrictive mobile networks needs a deployed TURN service and server-side `BEN_TURN_URLS` / `BEN_TURN_SHARED_SECRET`.
- Physical-device checks for MapLibre camera/pins, media permissions and upload recovery, notifications, moderation and wallet remain with the app owner.

## Scope boundaries

BEN Web/desktop and large-audience SFU live streaming are separate platform/infrastructure work; they should not be claimed as completed native Flutter modules. The current live transport remains peer-to-peer and should be audience-limited until an SFU is selected and deployed.

## Product invariants

- Keep `BEN | Harita | + | Mesajlar | Profil`.
- Keep MapLibre 3D as the single active map experience and preserve memory pins/clusters.
- Preserve turquoise create action, BEN dark/turquoise design system, Story/permanent-memory distinction and Anı Ağacı.
- Keep `main` untouched; continue on `ui/ben-design-system-v1`.
- APK/IPA creation and physical-device testing remain user-started.
