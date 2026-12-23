import time

from fastapi import HTTPException, status
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.identity import AuthRateLimit


async def enforce_rate_limit(
    db: AsyncSession,
    bucket_key: str,
    *,
    limit: int,
    window_seconds: int,
) -> None:
    now = int(time.time())
    row = (
        await db.execute(
            select(AuthRateLimit)
            .where(AuthRateLimit.bucket_key == bucket_key)
            .with_for_update()
        )
    ).scalar_one_or_none()

    if row is None:
        db.add(AuthRateLimit(bucket_key=bucket_key, attempts=1, reset_at=now + window_seconds))
    elif row.reset_at <= now:
        row.attempts = 1
        row.reset_at = now + window_seconds
    elif row.attempts >= limit:
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail={"message": "Çok fazla deneme yapıldı. Daha sonra tekrar dene.", "code": "RATE_LIMITED"},
        )
    else:
        row.attempts += 1

    # Persist throttling even when the following credential check fails.
    await db.commit()
