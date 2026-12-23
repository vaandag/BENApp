# BENApp Python API

This FastAPI service is the target backend for replacing the existing PHP API.
It currently runs in parallel with PHP and is not yet a production replacement.
The Flutter client and production server remain on the legacy API until every
route and data migration gate passes.

## Compatibility contract

- Public API root: /api (the same root used by the current Flutter client).
- Health routes: GET /api/health, /api/health/live and /api/health/ready.
- Existing clients expect the PHP response envelope: ok, message, code, token,
  user and each route-specific payload.
- Sessions use random opaque bearer tokens; only SHA-256 digests are persisted.
- Existing PHP bcrypt password hashes are verified; new hashes are Argon2id.
  A successful login upgrades a legacy bcrypt hash.
- Production Flutter URL must not be changed until route and data parity is proven.

## Implemented

- FastAPI with request IDs, CORS, compatible error responses and lifespan cleanup.
- Async SQLAlchemy and Alembic.
- Initial PostgreSQL/PostGIS identity schema.
- Registration, login, current-user, logout and authenticated password change.
- Bcrypt verification for existing PHP users, Argon2id for new password hashes.
- Identity and health integration tests.

## Requirements

Python 3.12+, PostgreSQL with PostGIS, and a deployment secret manager.
Redis is a target dependency for distributed limits, cache and realtime fanout,
but the production Redis service is not provisioned by this repository commit.

## Windows / WSL setup

    cd backend-python
    python3.12 -m venv .venv
    source .venv/bin/activate
    python -m pip install --upgrade pip
    python -m pip install -e ".[dev]"
    python -m pytest

For a configured local PostgreSQL database, copy .env.example to .env and run:

    alembic upgrade head
    uvicorn app.main:app --reload --host 127.0.0.1 --port 8001

The client-compatible login route is http://127.0.0.1:8001/api/auth/login.
This local service is not connected to production and does not migrate the live DB.

## Data safety

The PHP API uses SQLite/PDO and ordered migrations; this service uses PostgreSQL/
PostGIS. Never point both implementations at the same database. The production
conversion needs an export/import rehearsal that preserves IDs, foreign keys,
password hashes, session digests/expiry, privacy, notification targets, media
references and financial ledgers. Require backups, checksums, test restore and a
rollback plan before cutover.

## Quality

    ruff check app tests
    ruff format --check app tests
    python -m pytest
    alembic check

API parity is tracked in API_COMPATIBILITY.md. Placeholders do not count as
migrated routes.
