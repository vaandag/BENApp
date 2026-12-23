from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api.routes.health import router as health_router
from app.config import get_settings
from app.database import dispose_database

settings = get_settings()

app = FastAPI(
    title="BENApp Python API",
    description="Parallel API foundation for the incremental BENApp backend migration.",
    version=settings.version,
    docs_url=f"{settings.api_prefix}/docs" if settings.environment != "production" else None,
    redoc_url=None,
)

if settings.cors_origins:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "X-Request-Id"],
    )

app.include_router(
    health_router,
    prefix=f"{settings.api_prefix}/health",
)


@app.on_event("shutdown")
async def shutdown() -> None:
    await dispose_database()
