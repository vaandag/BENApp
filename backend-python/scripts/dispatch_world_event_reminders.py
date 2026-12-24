import asyncio

from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.config import get_settings
from app.services.world_event_reminders import dispatch_due_world_event_reminders


async def main() -> None:
    settings = get_settings()
    if not settings.database_url:
        raise RuntimeError("BEN_DATABASE_URL must be configured for reminder dispatch.")

    engine = create_async_engine(settings.database_url, pool_pre_ping=True)
    factory = async_sessionmaker(engine, expire_on_commit=False, autoflush=False)
    try:
        async with factory() as db:
            result = await dispatch_due_world_event_reminders(db, limit=200)
            print(
                "World event reminders: "
                f"scanned={result['scanned']} "
                f"delivered={result['delivered']} "
                f"skipped={result['skipped']}"
            )
    finally:
        await engine.dispose()


if __name__ == "__main__":
    asyncio.run(main())
