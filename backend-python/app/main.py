from contextlib import asynccontextmanager
import re
import secrets
from typing import Any

from fastapi import FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.api.routes.health import router as health_router
from app.api.routes.identity import router as identity_router
from app.api.routes.account import router as account_router
from app.api.routes.clans import router as clans_router
from app.api.routes.memories import router as memories_router
from app.api.routes.collections import router as collections_router
from app.api.routes.social import router as social_router
from app.api.routes.trust import router as trust_router
from app.api.routes.messaging import router as messaging_router
from app.api.routes.notifications import router as notifications_router
from app.api.routes.live import router as live_router
from app.api.routes.media import router as media_router
from app.api.routes.economy import router as economy_router
from app.api.routes.world import router as world_router
from app.api.routes.progression import router as progression_router
from app.api.routes.regions import router as regions_router
from app.api.routes.regional_chat import router as regional_chat_router
from app.config import get_settings
from app.database import dispose_database

settings = get_settings()
if settings.environment == "production" and not settings.moderation_required:
    raise RuntimeError("BEN_MODERATION_REQUIRED=1 is required in production.")
_REQUEST_ID_RE = re.compile(r"^[A-Za-z0-9._:-]{1,128}$")


@asynccontextmanager
async def lifespan(_: FastAPI):
    yield
    await dispose_database()


app = FastAPI(
    title="BEN API",
    description="Python replacement API for BENApp; compatible routes remain under /api.",
    version=settings.version,
    docs_url=f"{settings.api_prefix}/docs" if settings.environment != "production" else None,
    redoc_url=None,
    lifespan=lifespan,
)

if settings.cors_origins:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=settings.cors_origins,
        allow_credentials=True,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "X-Request-Id", "X-Upload-Id"],
        expose_headers=["X-Request-Id", "Content-Range", "Accept-Ranges"],
    )


@app.middleware("http")
async def request_context(request: Request, call_next):
    incoming = request.headers.get("X-Request-Id", "").strip()
    request_id = incoming if _REQUEST_ID_RE.fullmatch(incoming) else secrets.token_hex(12)
    request.state.request_id = request_id
    response = await call_next(request)
    response.headers["X-Request-Id"] = request_id
    response.headers.setdefault("Cache-Control", "no-store")
    return response


def _error_payload(request: Request, message: str, code: str) -> dict[str, Any]:
    return {
        "ok": False,
        "message": message,
        "code": code,
        "request_id": getattr(request.state, "request_id", None),
    }


@app.exception_handler(HTTPException)
async def http_error_handler(request: Request, exc: HTTPException) -> JSONResponse:
    if isinstance(exc.detail, dict):
        message = str(exc.detail.get("message", "İstek tamamlanamadı."))
        code = str(exc.detail.get("code", "REQUEST_FAILED"))
    else:
        message, code = str(exc.detail), "REQUEST_FAILED"
    return JSONResponse(
        status_code=exc.status_code,
        content=_error_payload(request, message, code),
        headers=exc.headers,
    )


@app.exception_handler(RequestValidationError)
async def validation_error_handler(request: Request, _: RequestValidationError) -> JSONResponse:
    return JSONResponse(
        status_code=422,
        content=_error_payload(request, "İstek doğrulanamadı.", "VALIDATION_ERROR"),
    )


app.include_router(health_router, prefix=settings.api_prefix)
app.include_router(identity_router, prefix=settings.api_prefix)
app.include_router(account_router, prefix=settings.api_prefix)
app.include_router(clans_router, prefix=settings.api_prefix)
app.include_router(memories_router, prefix=settings.api_prefix)
app.include_router(collections_router, prefix=settings.api_prefix)
app.include_router(social_router, prefix=settings.api_prefix)
app.include_router(trust_router, prefix=settings.api_prefix)
app.include_router(messaging_router, prefix=settings.api_prefix)
app.include_router(notifications_router, prefix=settings.api_prefix)
app.include_router(live_router, prefix=settings.api_prefix)
app.include_router(media_router, prefix=settings.api_prefix)
app.include_router(economy_router, prefix=settings.api_prefix)
app.include_router(world_router, prefix=settings.api_prefix)
app.include_router(progression_router, prefix=settings.api_prefix)
app.include_router(regions_router, prefix=settings.api_prefix)
app.include_router(regional_chat_router, prefix=settings.api_prefix)
