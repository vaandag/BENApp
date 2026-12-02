# BEN API — V192

PHP + SQLite development backend for BENApp. V192 adds a production-oriented foundation while keeping the existing endpoint contract compatible with the current Flutter client.

## Local run

```bat
D:\php\php.exe -S 0.0.0.0:8080 -t D:\BENApp\mobileackend\public
```

Health:
```bat
curl http://127.0.0.1:8080/api/health
```

Expected service version: `192`.

## Environment
- `BEN_ALLOWED_ORIGIN` — production CORS origin; when unset, development remains `*`.
- `BEN_DEBUG=1` — returns the internal exception text for local debugging. Leave unset/0 outside local development.
- `BEN_ADMIN_USER_IDS` — comma-separated positive user IDs permitted to use the moderation panel. Leave unset to disable admin access.

For local moderation testing, `start_ben_server.bat` asks for administrator user IDs. Enter the numeric ID(s) from `backend/public/data/ben.sqlite`; press Enter to keep the admin panel disabled. Production deployments must configure `BEN_ADMIN_USER_IDS` in the hosting environment and restart PHP workers.

See `ADMIN_MODERATION_DEPLOYMENT.md` for the complete setup.

## Production notes
PHP built-in server + SQLite are still for local development/testing. Before opening BEN to real traffic, use HTTPS, a production web server, managed database, object storage/CDN, backups, rate limiting, structured logs and an actual realtime transport for chat/live.


## Live voice/video and TURN relay

The live WebRTC API exposes `GET /api/live/ice-servers`. STUN discovery works without private credentials, but mobile carriers and restrictive NATs may require a TURN relay. The API creates short-lived Coturn REST credentials; the shared TURN secret must stay on the PHP host and must never be included in the Flutter app or committed to Git.

See [LIVE_TURN_SETUP.md](LIVE_TURN_SETUP.md) for the Coturn service, TLS, firewall and hosting environment configuration. A TURN service still has to be provisioned on the hosting infrastructure and the two environment variables set there before the API reports `turn_available: true`.
