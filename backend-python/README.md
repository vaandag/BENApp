# BENApp Python API — foundation

This service is the first, parallel step in the PHP-to-Python backend migration.

**It is not yet a replacement for the production PHP API.** The current Flutter app,
production API, SQLite database, media storage, and PHP deployment remain unchanged.
Do not point `BEN_API_URL` at this service until endpoint parity and acceptance tests
are complete.

## Current scope

- FastAPI application and versioned `/api/v2` namespace.
- `GET /api/v2/health/live` for process liveness.
- `GET /api/v2/health/ready` for database-backed readiness.
- Environment-based configuration with no committed secrets.
- Async SQLAlchemy engine using PostgreSQL's asyncpg driver.
- Automated API tests and a dedicated GitHub Actions quality workflow.

The readiness endpoint intentionally returns HTTP 503 until a reachable database is
configured. This is expected for a fresh checkout.

## Requirements

- Python 3.12 or newer.
- PostgreSQL for local database-readiness checks. No database is created or migrated
  automatically by this foundation.

## Windows / PowerShell setup

From the repository root:

```powershell
cd backend-python
py -3.12 -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install --upgrade pip
python -m pip install -e ".[dev]"
python -m pytest
uvicorn app.main:app --reload --port 8001
```

Then open:

- `http://127.0.0.1:8001/api/v2/health/live`
- `http://127.0.0.1:8001/api/v2/health/ready`

To test database readiness, copy `.env.example` to `.env`, set
`BEN_DATABASE_URL` to a reachable PostgreSQL database, and restart the service.
The URL must use the `postgresql+asyncpg://` scheme.

## Migration safety rules

1. The PHP API remains the live source of truth until every route has a Python
   equivalent and the compatibility suite passes.
2. Do not delete PHP modules, PHP tests, SQLite data, uploaded media, or deployment
   scripts during the migration.
3. Do not change Flutter's production API URL as part of this foundation commit.
4. Do not reset or auto-convert the production database. Schema mapping, backups,
   rehearsed restore, ID preservation, and a verified rollback plan are prerequisites.
5. Preserve endpoint paths, HTTP methods, response envelopes, authorization,
   ownership/privacy checks, rate limits, moderation, and media access semantics.
6. Keep secrets in environment configuration or the deployment secret manager.
7. No production deployment is configured by this repository change.

## Next migration stages

See [MIGRATION_STATUS.md](MIGRATION_STATUS.md) for domain parity gates and ordering.
The next implementation work is to define and test the identity/session compatibility
contract before migrating user-facing write routes.
