from fastapi import APIRouter, HTTPException, status

from app.config import get_settings
from app.database import database_is_ready

router = APIRouter()


@router.get("/live", tags=["health"])
async def liveness() -> dict[str, str | bool]:
    """Report that the API process is running; no external dependency is required."""
    settings = get_settings()
    return {
        "ok": True,
        "service": settings.service_name,
        "version": settings.version,
        "status": "alive",
    }


@router.get("/ready", tags=["health"])
async def readiness() -> dict[str, str | bool]:
    """Report readiness only when the configured PostgreSQL database is reachable."""
    if not await database_is_ready():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail={
                "ok": False,
                "status": "not_ready",
                "dependency": "database",
            },
        )

    return {"ok": True, "status": "ready"}
