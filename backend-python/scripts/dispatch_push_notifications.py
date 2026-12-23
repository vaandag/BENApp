from __future__ import annotations

import asyncio
import logging

from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.config import get_settings
from app.services.push_dispatch import dispatch_pending_push_notifications

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger("ben.push-dispatch")


async def main() -> None:
    settings = get_settings()
    if not settings.database_url:
        raise RuntimeError("BEN_DATABASE_URL must be configured for push dispatch.")
    engine = create_async_engine(settings.database_url, pool_pre_ping=True)
    factory = async_sessionmaker(engine, expire_on_commit=False, autoflush=False)
    try:
        async with factory() as db:
            result = await dispatch_pending_push_notifications(db, limit=100)
            logger.info(
                "Push dispatch: queued=%s processed=%s accepted=%s failed=%s skipped=%s deferred=%s",
                result["queued"],
                result["processed"],
                result["accepted"],
                result["failed"],
                result["skipped"],
                result["deferred"],
            )
    finally:
        await engine.dispose()


if __name__ == "__main__":
    asyncio.run(main())
