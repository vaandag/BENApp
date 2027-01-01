# BEN Production Environment — Ubuntu 24.04 / PHP 8.3

This document describes how to pass backend secrets to PHP-FPM without committing them to Git or embedding them in mobile builds.

## Secret file

Create a root-owned environment file outside the repository:

```bash
sudo install -d -o root -g root -m 700 /etc/benapp
sudo install -o root -g root -m 600 /dev/null /etc/benapp/benapp.env
sudo nano /etc/benapp/benapp.env
```

Use the following keys only when the corresponding service is configured:

```ini
BEN_MODERATION_REQUIRED=1
BEN_MODERATION_BLOCKED_TERMS_JSON='["<operator-reviewed term 1>","<operator-reviewed phrase 2>"]'
BEN_TURN_URLS=turn:turn.example.com:3478?transport=udp,turns:turn.example.com:5349?transport=tcp
BEN_TURN_SHARED_SECRET=REPLACE_WITH_COTURN_SHARED_SECRET
BEN_RESEND_API_KEY=re_REPLACE_WITH_RESEND_API_KEY
BEN_MAIL_FROM="BEN <noreply@example.com>"
BEN_FCM_SERVICE_ACCOUNT_JSON_BASE64=BASE64_ENCODED_FIREBASE_SERVICE_ACCOUNT_JSON
```

Use the actual coturn endpoints and secret from the TURN provider. Verify the sender domain with Resend before setting `BEN_MAIL_FROM`. Never copy actual credentials into the repository, issue tracker, app bundle or support chat. The FCM service-account JSON must be base64-encoded and remain server-side; it is never a Flutter build define. See `backend/FCM_PUSH_DEPLOYMENT.md` for the Firebase/APNs setup.

## Pass secrets through systemd and PHP-FPM

Open the PHP-FPM service override:

```bash
sudo systemctl edit php8.3-fpm
```

Add:

```ini
[Service]
EnvironmentFile=/etc/benapp/benapp.env
```

Then edit `/etc/php/8.3/fpm/pool.d/www.conf` and add these lines inside the existing `[www]` pool:

```ini
env[BEN_MODERATION_REQUIRED] = $BEN_MODERATION_REQUIRED
env[BEN_MODERATION_BLOCKED_TERMS_JSON] = $BEN_MODERATION_BLOCKED_TERMS_JSON
env[BEN_TURN_URLS] = $BEN_TURN_URLS
env[BEN_TURN_SHARED_SECRET] = $BEN_TURN_SHARED_SECRET
env[BEN_RESEND_API_KEY] = $BEN_RESEND_API_KEY
env[BEN_MAIL_FROM] = $BEN_MAIL_FROM
```

Keep `clear_env` enabled; explicitly passing only the required values avoids exposing the full service environment to PHP workers.

Reload and validate:

```bash
sudo systemctl daemon-reload
sudo php-fpm8.3 -t
sudo systemctl reload php8.3-fpm
```

## User-generated content pre-filter

- Production must keep `BEN_MODERATION_REQUIRED=1` and provide `BEN_MODERATION_BLOCKED_TERMS_JSON` as a JSON array of operator-reviewed words/phrases for the languages BEN supports.
- The list accepts 1–250 phrases, each 2–120 characters. Unicode letters/numbers and whole-token phrase boundaries are used; punctuation is normalized so inserting punctuation does not bypass a match.
- The API fails closed (HTTP 503 on new/edit content) when production requires moderation but the list is missing or invalid. The local `backend/start_ben_server.bat` launcher explicitly defaults to `BEN_MODERATION_REQUIRED=0`; CI also sets this development/test bypass.
- This is a baseline text pre-filter, not image/video classification, contextual abuse detection or staffed moderation. It does not replace user reports, blocking, timely review, published contact details or a tested escalation process.

## Safe verification

- Authenticated `GET /api/live/ice-servers` should return `turn_available: true` only when the URL list and shared secret are both present and at least one URL passes validation. This confirms configuration and credential generation, not real relay reachability.
- Test a publisher and viewer on separate devices and separate networks. A TURN URL that parses successfully may still be unreachable because of firewall, DNS, certificate or provider configuration.
- Password recovery uses the Resend API. Without both `BEN_RESEND_API_KEY` and `BEN_MAIL_FROM`, requests fail closed with HTTP 503. Never tell users an email was sent unless the provider accepted the request.
- Do not print environment values to terminal logs or use `phpinfo()` on a public server.

## Rollback

To disable either integration, remove only its two keys from `/etc/benapp/benapp.env`, reload PHP-FPM and verify the expected disabled behavior. Do not delete unrelated app secrets or the SQLite database.
