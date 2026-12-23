# BENApp Python API

This is the new Python backend being built to replace the current PHP API. It is
currently a parallel migration service, not yet a production replacement. The
existing Flutter client still uses the legacy /api contract and the PHP server
remains authoritative until every required route and data migration gate is passed.

## Compatibility contract

- Public API root: /api (same root expected by the current Flutter client).
- Health: GET /api/health, GET /api/health/live, GET /api/health/ready.
- Existing clients continue to expect the current PHP response envelope:
  ok, message, code, token, user, and route-specific fields.
- Bearer sessions use opaque random tokens; only SHA-256 digests are stored.
- Current PHP bcrypt password hashes are verified during migration; new hashes
  are Argon2id. A successful login transparently upgrades an old bcrypt hash.
- The existing PHP production URL must not be switched to this service until
  the endpoint and database parity checklist is complete.

## Implemented in this foundation

- FastAPI app with request IDs, CORS, a consistent error envelope and lifespan cleanup.
- Async SQLAlchemy session factory.
- PostgreSQL + PostGIS migration environment (Alembic).
- Initial identity tables: users, sessions and authentication rate limits.
- Compatible registration, login, current-user, logout and password-change routes.
- Automated identity and health smoke tests.

## Requirements

- Python 3.12+.
- PostgreSQL 16+ with permission to install/enable PostGIS.
- Redis is an optional next-stage dependency; do not silently fall back to a local
  in-memory cache for production rate limits or realtime fanout.

## Windows / WSL setup

From the repository root:

    cd backend-python
    python3.12 -m venv .venv
    source .venv/bin/activate
    python -m pip install --upgrade pip
    python -m pip install -e ".[dev]"
    python -m pytest

Configure a local PostgreSQL database and copy .env.example to .env.
For local startup:

    alembic upgrade head
    uvicorn app.main:app --reload --host 127.0.0.1 --port 8001

The app uses the same API path pattern as Flutter, for example
http://127.0.0.1:8001/api/auth/login. It is deliberately not configured as
the production BEN API endpoint.

## Database migration safety

The old PHP backend uses SQLite/PDO and ordered legacy migrations. This Python
service uses PostgreSQL/PostGIS. Do not point both implementations at one database.
The production conversion needs a separately rehearsed export/import that preserves
numeric IDs, password hashes, session digests/expiry, all foreign keys, privacy,
notifications, media references and financial ledgers. The final switch requires
a verified backup, row-count/checksum reconciliation, restored-media checks and
a tested rollback.

## Development quality gates

    ruff check app tests
    ruff format --check app tests
    python -m pytest
    alembic check

See MIGRATION_STATUS.md and API_COMPATIBILITY.md. A route is only marked migrated
when its implementation and parity tests exist; placeholders do not count.
