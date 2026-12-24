from fastapi import APIRouter, HTTPException, status

from app.config import get_settings
from app.database import database_is_ready

router = APIRouter()


@router.get("/health", tags=["health"])
async def health() -> dict[str, str | bool]:
    settings = get_settings()
    return {"ok": True, "service": settings.service_name, "version": settings.version}


@router.get("/health/live", tags=["health"])
async def liveness() -> dict[str, str | bool]:
    return {"ok": True, "status": "alive"}


@router.get("/health/ready", tags=["health"])
async def readiness() -> dict[str, str | bool]:
    if not await database_is_ready():
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail={"message": "Veritabanı hazır değil.", "code": "DATABASE_NOT_READY"},
        )
    return {"ok": True, "status": "ready"}
