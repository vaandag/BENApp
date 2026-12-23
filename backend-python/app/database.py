from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncEngine, create_async_engine

from app.config import get_settings

_engine: AsyncEngine | None = None


def get_engine() -> AsyncEngine:
    global _engine

    settings = get_settings()
    if not settings.database_url:
        raise RuntimeError("BEN_DATABASE_URL is not configured")

    if _engine is None:
        _engine = create_async_engine(
            settings.database_url,
            pool_pre_ping=True,
            pool_size=5,
            max_overflow=5,
        )

    return _engine


async def database_is_ready() -> bool:
    try:
        engine = get_engine()
        async with engine.connect() as connection:
            await connection.execute(text("SELECT 1"))
        return True
    except Exception:
        # Do not expose connection strings or driver errors through health endpoints.
        return False


async def dispose_database() -> None:
    global _engine

    if _engine is not None:
        await _engine.dispose()
        _engine = None
