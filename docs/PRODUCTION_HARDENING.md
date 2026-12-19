# BENApp production hardening and deployment checklist

This branch keeps the existing five-item navigation and BEN visual system. The following server and platform settings are intentionally supplied by the deployment owner; credentials and private keys must not be committed to Git.

## Public API

Set the GitHub repository Actions secrets:

- `BEN_API_URL`: the public HTTPS API root, for example `https://api.example.com/api`.
- `BEN_MAPTILER_KEY`: the MapTiler key used by the map build, when MapTiler is enabled.

The iOS SideStore package workflow is started manually after CI analysis and tests pass. It uses the workflow's `api_url` input when provided; otherwise it uses the `BEN_API_URL` repository secret. The build refuses empty, non-HTTPS, local/private-network and non-`/api` URLs. The Flutter app configuration independently refuses HTTP URLs in release mode. Debug builds retain their local emulator/simulator defaults.

For local Android development, the debug build uses the emulator URL `http://10.0.2.2:8080/api`; the iOS simulator uses `http://127.0.0.1:8080/api`. Set `BEN_API_URL` explicitly to your computer's LAN address when testing on a physical Android or iPhone device.

## API front-controller routing

Every virtual API path (for example `/api/auth/login` or `/api/memories/map`) must be sent to `backend/public/index.php`. A server that only serves existing files will return 404 before BEN's endpoint dispatcher can run.

- **PHP built-in server:** start it with `backend/public/router.php` as the router script. The repository launcher `backend/start_ben_server.bat` now does this and keeps existing public files directly accessible.
- **Apache:** deploy `backend/public/.htaccess`, enable `mod_rewrite`, and allow `AllowOverride All` for the public document root.
- **Nginx:** inside the public document-root location, use `try_files $uri $uri/ /index.php?$query_string;`. Keep the host's existing PHP-FPM location and socket configuration.

After deployment, verify `GET /api/health` returns JSON with `ok: true` and `version: "200"`. In local development, `BEN_DEBUG=1` adds the HTTP method and normalized path to an application-level `ENDPOINT_NOT_FOUND` response. An HTML/plain 404 indicates the request did not reach the PHP front controller.

## PHP storage permissions

The PHP process must be able to write to:

- `backend/data/` for the SQLite database and its WAL/SHM files.
- `backend/storage/media/` for uploaded photo and video files.

Keep `backend/storage/` outside the public web root. The API now serves media from the authenticated `/api/media/{filename}` route and checks the associated memory's public/follower/private visibility before streaming the file. Video byte-range requests are supported.

The API migrates files from the legacy `backend/public/uploads/media/` directory when it next receives a request and rewrites the existing database URLs. Apache deployments also have a deny rule in `backend/public/uploads/media/.htaccess`. For Nginx or another web server, configure a matching deny rule for the legacy public upload path and move any remaining files to `backend/storage/media/` before exposing the new build.

Avatar images remain public profile assets; memory media does not.

## Live streaming relay (TURN)

The app fetches ICE server configuration from the authenticated `GET /api/live/ice-servers` endpoint. STUN fallback is always returned. A TURN relay is added only when both server environment variables are set:

- `BEN_TURN_URLS`: comma-separated TURN/TURNS URLs, including the transport options supported by your TURN provider, for example `turn:turn.example.com:3478?transport=udp,turns:turn.example.com:5349?transport=tcp`.
- `BEN_TURN_SHARED_SECRET`: the shared secret configured on the TURN service for REST-style, time-limited credentials.

The API creates a one-hour username/credential pair per authenticated user using HMAC-SHA1. Configure your TURN service (for example coturn) to use the same shared secret and REST authentication. Do not put the shared secret in Flutter code, a Dart define, or a public repository. Open the required UDP/TCP relay ports in your server firewall.

Without a TURN service, some mobile networks and symmetric NATs may still prevent direct peer-to-peer calls; the client will continue to try STUN but cannot guarantee connection.

## Android release signing

The Android release build no longer uses the debug signing key. Create a private upload keystore, copy `android/key.properties.example` to `android/key.properties`, then replace the placeholders with the keystore's values. Set `storeFile` to the path of your own keystore. Both `key.properties` and keystore files are ignored by Git.

Do not share the keystore or its passwords. Release build tasks intentionally stop until a complete signing configuration is present. Debug builds remain unaffected.

## Google Play signed App Bundle workflow

Run **BENApp Google Play Store Bundle** manually from the `ui/ben-design-system-v1` branch after the quality gate is green. The workflow runs PHP syntax/backend tests, Flutter Analyze and Flutter tests, then builds and verifies a signed release `.aab`. It does not upload to Play Console; download the `BENApp-Android-Play-AAB` artifact and complete the Play Console review/submission steps there.

Configure these repository Actions secrets before running the build:

- `BEN_ANDROID_KEYSTORE_BASE64` — the upload keystore file encoded as one Base64 value.
- `BEN_ANDROID_STORE_PASSWORD` — keystore password.
- `BEN_ANDROID_KEY_PASSWORD` — upload-key password.
- `BEN_ANDROID_KEY_ALIAS` — upload-key alias.
- `BEN_API_URL` — optional override for the production HTTPS API root; otherwise the workflow uses the current `https://api.bicanem.store/api` default.
- `BEN_MAPTILER_KEY` — optional MapTiler key when that provider is enabled.

On Windows PowerShell, create the Base64 value locally with:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("android\upload-keystore.jks"))
```

Paste the output directly into the GitHub Actions secret. Do not send keystore files or passwords in chat, issues, or commits. Keep a separate offline backup of the upload keystore and its passwords. Google Play App Signing and the upload key have different roles; follow the Play Console's app-signing setup and retain the original upload key securely.

## User-generated content filtering

The Trust module now applies a shared server-side text pre-filter to public memory text, profile text, comments, direct messages, live/regional chat, clan names/descriptions/messages and clan events/missions. Private Journal entries are excluded from the public-content filter. The filter is configurable through the PHP environment:

- `BEN_MODERATION_REQUIRED=1` in production (the default when unset).
- `BEN_MODERATION_BLOCKED_TERMS_JSON` containing a JSON array of reviewed words/phrases. Keep the list owned and reviewed by the BEN moderation operator; do not add guesses or unreviewed language lists to source control.

When required moderation is not configured or the JSON is malformed, new/edit user content fails closed with HTTP 503. Local development defaults to `BEN_MODERATION_REQUIRED=0`, and CI sets this explicit test bypass. The text pre-filter is only one safeguard; it does not inspect image/video content or replace report handling, human response targets, published support contact, or an operational appeals process. Those remain App Store UGC release gates.

## Local verification

Run from the `mobile` project directory:

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze --no-fatal-infos
flutter test
```

The CI branch workflow runs analysis and tests on each push to `ui/ben-design-system-v1`. The iOS IPA workflow is manual and runs after the tests.

## Rate limits

The API stores only hashed rate-limit bucket keys and counters in SQLite. The current fixed windows are:

- Login: 80 attempts per IP per hour and 10 attempts per account/email per 15 minutes.
- Registration: 10 attempts per IP per hour and 3 attempts per email per day.
- Avatar uploads: 12 per user per hour; memory media uploads: 20 per user per hour.
- Comments: 80 per user per hour; messages: 120 per user per hour.

The PHP rate limiter uses `REMOTE_ADDR`. When running behind a reverse proxy or load balancer, configure the web server's trusted client-IP handling so PHP receives the real client address. Do not blindly trust arbitrary `X-Forwarded-For` headers.


## iOS SideStore package

1. Open GitHub Actions and run **BENApp CI and iOS IPA Build** on `ui/ben-design-system-v1`.
2. Leave `api_url` blank to use the repository secret `BEN_API_URL`, or enter the same public HTTPS API root for one run.
3. Download the `BENApp-iOS-unsigned` artifact from the successful workflow run.
4. The workflow creates an unsigned IPA for SideStore-style sideloading. This is not an App Store-signed distribution package. App Store distribution requires Apple Developer signing and provisioning.

## Pre-release blockers

- Deploy and verify the production PHP API and SQLite migration before connecting release clients.
- Configure public HTTPS, writable private database/media storage, backups and monitoring.
- Configure TURN credentials and relay ports before advertising reliable live video across mobile networks.
- Set `BEN_ADMIN_USER_IDS` only after confirming the intended administrator account IDs.
- Replace every bracketed placeholder in the public privacy policy and terms with the real operator, support, retention, hosting and subprocessors information. Obtain legal review before publication.
- Test login, upload, privacy/blocked-media access, Story expiry, search, comments/replies, messaging, notifications and MapLibre 3D pins on physical iPhone and Android devices.
- iOS unsigned IPA is for sideload testing; App Store submission requires Apple signing. Android Play release requires a private upload keystore and signing configuration; never commit those secrets.


## Account password recovery

The Identity module sends one-time recovery codes through Resend. Set `BEN_RESEND_API_KEY` and `BEN_MAIL_FROM` in the production PHP environment and verify the sender domain with the provider. Do not add API keys to GitHub source, Flutter assets, Dart defines or app preferences. Codes are stored as password hashes, expire after 15 minutes and allow five failed attempts. A successful reset consumes the code and revokes all existing sessions. Keep the host clock synchronized so expiry checks remain reliable.
