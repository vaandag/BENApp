from datetime import UTC, datetime, timedelta
from pathlib import Path
import hashlib
import json
import math
import re
from typing import Any
from urllib.parse import urlsplit

from fastapi import APIRouter, Body, Depends, Header, HTTPException, Request
from sqlalchemy import and_, exists, func, not_, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.database import get_db
from app.models.connect import MediaAsset
from app.models.identity import Session, User
from app.models.memory import Memory, MemoryLike, MemorySave
from app.models.social import Comment, Follow, UserBlock
from app.services.content_filter import enforce_text_moderation
from app.services.rate_limits import enforce_rate_limit
from app.services.sessions import token_digest, valid_bearer_token

router = APIRouter()
_ALLOWED_MEDIA_TYPES = {"photo", "text", "video", "music", "location"}
_ALLOWED_PRIVACY = {"public", "followers", "private"}
_ALLOWED_POST_TYPES = {"memory", "story"}
_ALLOWED_TEXT_STYLES = {"paper", "midnight", "ocean", "rose"}
_TAG_RE = re.compile(r"^[\w-]{1,32}$", re.UNICODE)


def _error(status: int, message: str, code: str) -> HTTPException:
    return HTTPException(status_code=status, detail={"message": message, "code": code})


def _parse_time(value: Any) -> datetime | None:
    if not isinstance(value, str) or not value.strip():
        return None
    try:
        parsed = datetime.fromisoformat(value.strip().replace("Z", "+00:00"))
    except ValueError:
        return None
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=UTC)
    return parsed.astimezone(UTC)


def validate_current_world_location(payload: dict[str, Any], now: datetime | None = None) -> dict[str, Any]:
    now = now or datetime.now(UTC)
    lat, lng = payload.get("lat"), payload.get("lng")
    if (
        lat is None
        or lng is None
        or not isinstance(lat, (int, float))
        or not isinstance(lng, (int, float))
        or not math.isfinite(float(lat))
        or not math.isfinite(float(lng))
        or abs(float(lat)) > 90
        or abs(float(lng)) > 180
    ):
        raise _error(422, "Paylaşım için bulunduğun güncel konum gerekli.", "CURRENT_LOCATION_REQUIRED")

    accuracy = payload.get("location_accuracy")
    if (
        not isinstance(accuracy, (int, float))
        or not math.isfinite(float(accuracy))
        or float(accuracy) < 0
        or float(accuracy) > 150
    ):
        raise _error(
            422,
            "Konum doğruluğu yeterli değil. Konumunu yenileyip tekrar dene.",
            "CURRENT_LOCATION_REQUIRED",
        )

    captured = _parse_time(payload.get("location_captured_at"))
    if captured is None or captured > now + timedelta(seconds=15) or now - captured > timedelta(seconds=30):
        raise _error(
            422,
            "Konum bilgisi güncel değil. Paylaşmadan önce konumunu yenile.",
            "CURRENT_LOCATION_REQUIRED",
        )

    return {
        "lat": float(lat),
        "lng": float(lng),
        "location_accuracy": float(accuracy),
        "location_captured_at": captured,
    }


async def _optional_user_id(db: AsyncSession, authorization: str | None) -> int:
    if not authorization:
        return 0
    scheme, _, token = authorization.partition(" ")
    token = token.strip()
    if scheme.lower() != "bearer" or not valid_bearer_token(token):
        return 0
    session_row = (
        await db.execute(
            select(Session).where(
                Session.token == token_digest(token),
                Session.expires_at > datetime.now(UTC),
            )
        )
    ).scalar_one_or_none()
    return int(session_row.user_id) if session_row else 0


async def _require_user(db: AsyncSession, authorization: str | None) -> User:
    if not authorization:
        raise _error(401, "Oturum gerekli.", "AUTH_REQUIRED")
    scheme, _, token = authorization.partition(" ")
    token = token.strip()
    if scheme.lower() != "bearer" or not valid_bearer_token(token):
        raise _error(401, "Oturum gerekli.", "AUTH_REQUIRED")
    session_row = (
        await db.execute(
            select(Session).where(
                Session.token == token_digest(token),
                Session.expires_at > datetime.now(UTC),
            )
        )
    ).scalar_one_or_none()
    if session_row is None:
        raise _error(401, "Oturum süresi dolmuş.", "SESSION_EXPIRED")
    user = await db.get(User, session_row.user_id)
    if user is None:
        raise _error(401, "Oturum süresi dolmuş.", "SESSION_EXPIRED")
    return user


async def _rate_limit(db: AsyncSession, request: Request, name: str, user_id: int, limit: int) -> None:
    address = request.client.host if request.client else "unknown"
    digest = hashlib.sha256(address.encode("utf-8")).hexdigest()
    await enforce_rate_limit(
        db,
        f"{name}-ip:{digest}",
        limit=limit * 2,
        window_seconds=60,
    )
    if user_id > 0:
        await enforce_rate_limit(
            db,
            f"{name}-user:{user_id}",
            limit=limit,
            window_seconds=60,
        )


def _visible_clause(viewer_id: int, *, include_journal: bool = False):
    not_blocked = not_(
        exists(
            select(UserBlock.blocker_id).where(
                or_(
                    and_(UserBlock.blocker_id == viewer_id, UserBlock.blocked_id == Memory.user_id),
                    and_(UserBlock.blocker_id == Memory.user_id, UserBlock.blocked_id == viewer_id),
                )
            )
        )
    )
    is_followed = exists(
        select(Follow.follower_id).where(
            Follow.follower_id == viewer_id,
            Follow.following_id == Memory.user_id,
        )
    )
    privacy = or_(
        Memory.privacy == "public",
        Memory.user_id == viewer_id,
        and_(Memory.privacy == "followers", is_followed),
    )
    conditions = [
        or_(Memory.expires_at.is_(None), Memory.expires_at > func.now()),
        not_blocked,
        privacy,
    ]
    if not include_journal:
        conditions.append(Memory.entry_format == "post")
    return and_(*conditions)


async def _cleanup_unreferenced_media(db: AsyncSession, media_url: str) -> None:
    """Delete a media object only after its last memory reference is gone."""
    parsed = urlsplit(media_url.strip())
    match = re.search(
        r"/api/media/([a-f0-9]{32}\.(?:jpg|png|webp|mp4|mov|webm|mp3|m4a|aac|wav|ogg|flac))$",
        parsed.path,
    )
    if match is None:
        return
    filename = match.group(1)
    media_path = f"/api/media/{filename}"
    still_referenced = await db.scalar(
        select(Memory.id)
        .where(
            or_(
                Memory.media_url == media_path,
                func.substr(Memory.media_url, -len(media_path)) == media_path,
            )
        )
        .limit(1)
    )
    if still_referenced is not None:
        return

    avatar_reference = await db.scalar(
        select(User.id)
        .where(
            or_(
                User.avatar_url == media_path,
                func.substr(User.avatar_url, -len(media_path)) == media_path,
            )
        )
        .limit(1)
    )
    if avatar_reference is not None:
        return

    asset = await db.scalar(
        select(MediaAsset).where(MediaAsset.stored_name == filename).limit(1)
    )
    if asset is None:
        return

    root = Path(get_settings().media_storage_root).expanduser().resolve()
    for directory in (root, root / ".quarantine"):
        candidate = directory / filename
        if candidate.is_symlink():
            return
        try:
            resolved = candidate.resolve(strict=False)
            if resolved.parent != directory.resolve(strict=False):
                return
            if resolved.exists():
                resolved.unlink()
        except OSError:
            # Keep the metadata if the file could not be safely removed.
            return

    await db.delete(asset)
    await db.commit()


def _serialize(row) -> dict[str, Any]:
    memory: Memory = row[0]
    try:
        tags = json.loads(memory.tags or "[]")
        if not isinstance(tags, list):
            tags = []
    except (TypeError, ValueError):
        tags = []
    return {
        "id": memory.id,
        "user_id": memory.user_id,
        "client_id": memory.client_id,
        "title": memory.title,
        "body": memory.body,
        "lat": memory.lat,
        "lng": memory.lng,
        "location_accuracy": memory.location_accuracy,
        "location_captured_at": memory.location_captured_at.isoformat() if memory.location_captured_at else None,
        "media_type": memory.media_type,
        "privacy": memory.privacy,
        "post_type": memory.post_type,
        "expires_at": memory.expires_at.isoformat() if memory.expires_at else None,
        "media_url": memory.media_url,
        "tags": tags,
        "text_card_style": memory.text_card_style,
        "entry_format": memory.entry_format,
        "created_at": memory.created_at.isoformat() if memory.created_at else None,
        "username": row.username,
        "avatar_url": row.avatar_url,
        "liked": bool(row.liked),
        "saved": bool(row.saved),
        "likes_count": int(row.likes_count or 0),
        "saves_count": int(row.saves_count or 0),
        "comments_count": int(row.comments_count or 0),
    }


def _memory_select(viewer_id: int):
    likes = (
        select(func.count())
        .select_from(MemoryLike)
        .where(MemoryLike.memory_id == Memory.id)
        .scalar_subquery()
    )
    saves = (
        select(func.count())
        .select_from(MemorySave)
        .where(MemorySave.memory_id == Memory.id)
        .scalar_subquery()
    )
    comments = (
        select(func.count())
        .select_from(Comment)
        .where(Comment.memory_id == Memory.id)
        .scalar_subquery()
    )
    liked = exists(
        select(MemoryLike.memory_id).where(
            MemoryLike.memory_id == Memory.id,
            MemoryLike.user_id == viewer_id,
        )
    )
    saved = exists(
        select(MemorySave.memory_id).where(
            MemorySave.memory_id == Memory.id,
            MemorySave.user_id == viewer_id,
        )
    )
    return (
        select(
            Memory,
            User.username.label("username"),
            User.avatar_url.label("avatar_url"),
            liked.label("liked"),
            saved.label("saved"),
            likes.label("likes_count"),
            saves.label("saves_count"),
            comments.label("comments_count"),
        )
        .join(User, User.id == Memory.user_id)
    )


def _validate_bounds(query) -> tuple[float, float, float, float]:
    values: list[float] = []
    for key in ("south", "west", "north", "east"):
        raw = query.get(key)
        try:
            value = float(raw)
        except (TypeError, ValueError):
            raise _error(422, "Harita alanı için dört geçerli koordinat gerekli.", "INVALID_MAP_QUERY") from None
        if not math.isfinite(value):
            raise _error(422, "Harita alanı koordinatları geçersiz.", "INVALID_MAP_QUERY")
        values.append(value)
    south, west, north, east = values
    if (
        south < -90
        or north > 90
        or south > north
        or west < -180
        or west > 180
        or east < -180
        or east > 180
    ):
        raise _error(422, "Harita alanı koordinatları geçersiz.", "INVALID_MAP_QUERY")
    return south, west, north, east


def _bounds_clause(bounds: tuple[float, float, float, float]):
    south, west, north, east = bounds
    longitude = (
        Memory.lng.between(west, east)
        if west <= east
        else or_(Memory.lng >= west, Memory.lng <= east)
    )
    return and_(
        Memory.lat.is_not(None),
        Memory.lng.is_not(None),
        Memory.lat.between(south, north),
        Memory.lat.between(-90, 90),
        Memory.lng.between(-180, 180),
        longitude,
    )


def _parse_filters(query):
    post_type = str(query.get("post_type", "all")).strip()
    media_type = str(query.get("media_type", "all")).strip()
    if post_type not in {"all", "story", "memory"}:
        raise _error(422, "Harita anı filtresi geçersiz.", "INVALID_MAP_QUERY")
    if media_type not in {"all", "photo", "video", "music", "location", "text"}:
        raise _error(422, "Harita içerik türü geçersiz.", "INVALID_MAP_QUERY")
    return post_type, media_type




def _php_int_cast(raw: Any, *, default: int = 0) -> int:
    """Match PHP's permissive (int) query-string cast used by legacy feed routes."""
    if raw is None:
        return default
    try:
        numeric = float(raw)
    except (TypeError, ValueError):
        numeric_match = re.match(r"^\\s*([+-]?\\d+)", str(raw))
        return int(numeric_match.group(1)) if numeric_match else 0
    if not math.isfinite(numeric):
        return 0
    return int(numeric)


def _escape_like_literal(value: str) -> str:
    """Escape SQL LIKE metacharacters so substring search matches PHP instr()."""
    return value.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


def _query_numeric_int(
    raw: Any,
    *,
    default: int,
    code: str,
    message: str,
    allow_empty_default: bool = False,
) -> int:
    if raw is None:
        return default
    if allow_empty_default and raw == "":
        return default
    try:
        numeric = float(raw)
    except (TypeError, ValueError):
        raise _error(422, message, code) from None
    if not math.isfinite(numeric):
        raise _error(422, message, code)
    return int(numeric)


def _tag_list(raw: Any, *, private: bool) -> list[str]:
    if not isinstance(raw, list) or len(raw) > 12:
        raise _error(422, "Bir anıya en fazla 12 etiket ekleyebilirsin.", "INVALID_MEMORY_TAGS")
    tags: list[str] = []
    seen: set[str] = set()
    for item in raw:
        if not isinstance(item, str):
            raise _error(422, "Etiket biçimi geçersiz.", "INVALID_MEMORY_TAGS")
        tag = re.sub(r"^#+", "", item.strip())
        if not tag:
            continue
        if not _TAG_RE.fullmatch(tag):
            raise _error(422, "Etiketler 1-32 karakter olmalı.", "INVALID_MEMORY_TAGS")
        normalized = tag.casefold()
        if normalized not in seen:
            seen.add(normalized)
            tags.append(normalized)
    return tags


def _memory_feed_search_patterns(search: str) -> tuple[str, str]:
    """Return separate literal substring patterns for text and hashtag fields."""
    text_needle = f"%{_escape_like_literal(search.lower())}%"
    tag_search = search.lstrip("#") or search
    tag_needle = f"%{_escape_like_literal(tag_search.lower())}%"
    return text_needle, tag_needle


@router.get("/memories", tags=["memories"])
async def feed(
    request: Request,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    viewer_id = await _optional_user_id(db, authorization)
    await _rate_limit(db, request, "memory-feed", viewer_id, 120)
    query = request.query_params
    scope = str(query.get("scope", "discover")).strip()
    limit = max(1, min(100, _php_int_cast(query.get("limit", "50"), default=50)))
    before_id = max(0, _php_int_cast(query.get("before_id", "0"), default=0))
    where = _visible_clause(viewer_id)

    if scope == "following":
        followed = exists(
            select(Follow.follower_id).where(
                Follow.follower_id == viewer_id,
                Follow.following_id == Memory.user_id,
            )
        )
        where = and_(
            or_(Memory.user_id == viewer_id, and_(Memory.privacy.in_(["public", "followers"]), followed)),
            or_(Memory.expires_at.is_(None), Memory.expires_at > func.now()),
            Memory.entry_format == "post",
            not_(
                exists(
                    select(UserBlock.blocker_id).where(
                        or_(
                            and_(UserBlock.blocker_id == viewer_id, UserBlock.blocked_id == Memory.user_id),
                            and_(UserBlock.blocker_id == Memory.user_id, UserBlock.blocked_id == viewer_id),
                        )
                    )
                )
            ),
        )
    elif scope == "liked":
        if viewer_id <= 0:
            raise _error(401, "Beğenilerini görmek için giriş yapmalısın.", "AUTH_REQUIRED")
        where = and_(
            where,
            exists(
                select(MemoryLike.memory_id).where(
                    MemoryLike.memory_id == Memory.id,
                    MemoryLike.user_id == viewer_id,
                )
            ),
        )
    elif scope == "journal":
        requested = _php_int_cast(query.get("user_id", "0"), default=0)
        if requested <= 0 or requested != viewer_id:
            raise _error(403, "Günlük kayıtlarına erişim yetkin yok.", "JOURNAL_FORBIDDEN")
        where = and_(
            Memory.user_id == viewer_id,
            Memory.entry_format == "journal",
            or_(Memory.expires_at.is_(None), Memory.expires_at > func.now()),
        )
    else:
        where = and_(where, Memory.entry_format == "post")

    requested_user = _php_int_cast(query.get("user_id", "0"), default=0)
    if requested_user > 0:
        where = and_(where, Memory.user_id == requested_user)
    if before_id > 0:
        where = and_(where, Memory.id < before_id)

    search = str(query.get("q", "")).strip()[:80]
    if search:
        text_needle, tag_needle = _memory_feed_search_patterns(search)
        where = and_(
            where,
            or_(
                func.lower(Memory.title).like(text_needle, escape="\\"),
                func.lower(Memory.body).like(text_needle, escape="\\"),
                func.lower(Memory.tags).like(tag_needle, escape="\\"),
                exists(
                    select(User.id).where(
                        User.id == Memory.user_id,
                        func.lower(User.username).like(text_needle, escape="\\"),
                    )
                ),
            ),
        )

    result = await db.execute(
        _memory_select(viewer_id).where(where).order_by(Memory.id.desc()).limit(limit)
    )
    return [_serialize(row) for row in result.all()]


@router.get("/memories/{memory_id:int}", tags=["memories"])
async def detail(
    memory_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    viewer_id = await _optional_user_id(db, authorization)
    statement = _memory_select(viewer_id).where(
        Memory.id == memory_id,
        _visible_clause(viewer_id, include_journal=True),
    )
    row = (await db.execute(statement)).first()
    if row is None:
        raise _error(404, "Anı bulunamadı veya görüntüleme yetkin yok.", "MEMORY_NOT_FOUND")
    return _serialize(row)


@router.get("/memories/map", tags=["world"])
async def map_discovery(
    request: Request,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    viewer_id = await _optional_user_id(db, authorization)
    await _rate_limit(db, request, "memory-map", viewer_id, 120)
    bounds = _validate_bounds(request.query_params)
    post_type, media_type = _parse_filters(request.query_params)
    limit_value = _query_numeric_int(
        request.query_params.get("limit", "100"),
        default=100,
        code="INVALID_MAP_QUERY",
        message="Harita sayfa boyutu geçersiz.",
    )
    limit = max(1, min(100, limit_value))
    before_raw = request.query_params.get("before_id")
    before_id = _query_numeric_int(
        before_raw,
        default=0,
        code="INVALID_MAP_QUERY",
        message="Harita sayfa imleci geçersiz.",
        allow_empty_default=True,
    )
    if before_raw not in (None, "") and before_id < 1:
        raise _error(422, "Harita sayfa imleci geçersiz.", "INVALID_MAP_QUERY")

    where = and_(_visible_clause(viewer_id), _bounds_clause(bounds))
    if post_type != "all":
        where = and_(where, Memory.post_type == post_type)
    if media_type != "all":
        where = and_(where, Memory.media_type == media_type)
    total = await db.scalar(select(func.count()).select_from(Memory).where(where)) or 0
    page_where = and_(where, Memory.id < before_id) if before_id > 0 else where
    result = await db.execute(
        _memory_select(viewer_id).where(page_where).order_by(Memory.id.desc()).limit(limit + 1)
    )
    rows = result.all()
    has_more = len(rows) > limit
    rows = rows[:limit]
    return {
        "ok": True,
        "items": [_serialize(row) for row in rows],
        "total_count": int(total),
        "next_cursor": int(rows[-1][0].id) if rows else before_id,
        "has_more": has_more,
    }


@router.get("/memories/map-density", tags=["world"])
async def map_density(
    request: Request,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    viewer_id = await _optional_user_id(db, authorization)
    await _rate_limit(db, request, "memory-map-density", viewer_id, 90)
    bounds = _validate_bounds(request.query_params)
    post_type, media_type = _parse_filters(request.query_params)
    try:
        cell_size = float(request.query_params.get("cell_size", "0.05"))
    except (TypeError, ValueError):
        raise _error(422, "Yoğunluk sorgusu geçersiz.", "INVALID_MAP_DENSITY_QUERY") from None
    limit_value = _query_numeric_int(
        request.query_params.get("limit", "240"),
        default=240,
        code="INVALID_MAP_DENSITY_QUERY",
        message="Yoğunluk sonucu sayısı geçersiz.",
    )
    limit = max(1, min(300, limit_value))
    if not math.isfinite(cell_size) or not 0.001 <= cell_size <= 1.0:
        raise _error(422, "Yoğunluk hücresi 0.001-1.0 derece arasında olmalı.", "INVALID_MAP_DENSITY_QUERY")

    where = and_(_visible_clause(viewer_id), _bounds_clause(bounds))
    if post_type != "all":
        where = and_(where, Memory.post_type == post_type)
    if media_type != "all":
        where = and_(where, Memory.media_type == media_type)
    total = int(await db.scalar(select(func.count()).select_from(Memory).where(where)) or 0)

    effective = cell_size
    groups = total
    for _ in range(64):
        lat_cell = func.round(Memory.lat / effective)
        lng_cell = func.round(Memory.lng / effective)
        group_query = (
            select(lat_cell, lng_cell)
            .select_from(Memory)
            .where(where)
            .group_by(lat_cell, lng_cell)
        )
        groups = int(await db.scalar(select(func.count()).select_from(group_query.subquery())) or 0)
        if groups <= limit:
            break
        effective = min(720.0, effective * max(1.5, math.sqrt(groups / limit) * 1.08))

    lat_cell = func.round(Memory.lat / effective)
    lng_cell = func.round(Memory.lng / effective)
    grouped = (
        select(
            func.avg(Memory.lat).label("lat"),
            func.avg(Memory.lng).label("lng"),
            func.count().label("count"),
        )
        .where(where)
        .group_by(lat_cell, lng_cell)
        .order_by(func.count().desc())
        .limit(limit)
    )
    rows = (await db.execute(grouped)).all()
    return {
        "ok": True,
        "cells": [{"lat": float(row.lat), "lng": float(row.lng), "count": int(row.count)} for row in rows],
        "total_count": total,
        "cell_size": effective,
    }


@router.post("/memories", tags=["memories"])
async def create_memory(
    request: Request,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await _rate_limit(db, request, "memory-create", user.id, 30)

    client_id = str(payload.get("client_id", "")).strip()
    if len(client_id) > 160:
        raise _error(422, "Anı kimliği çok uzun.", "INVALID_CLIENT_ID")
    if client_id:
        existing_id = await db.scalar(
            select(Memory.id).where(Memory.user_id == user.id, Memory.client_id == client_id).limit(1)
        )
        if existing_id:
            return {"ok": True, "id": int(existing_id), "deduplicated": True}

    title = str(payload.get("title", "Yeni BEN Anısı")).strip()
    body = str(payload.get("body", ""))
    media_type = str(payload.get("type", payload.get("media_type", "text")))
    privacy = str(payload.get("privacy", "public"))
    post_type = str(payload.get("post_type", "memory"))
    text_style = str(payload.get("text_card_style", "paper")).lower().strip()
    entry_format = str(payload.get("entry_format", "post")).lower().strip()
    if not title or len(title) > 160 or len(body) > 10000:
        raise _error(422, "Anı başlığı veya metni geçersiz.", "INVALID_MEMORY")
    if media_type not in _ALLOWED_MEDIA_TYPES:
        raise _error(422, "Anı türü geçersiz.", "INVALID_MEMORY_TYPE")
    if privacy not in _ALLOWED_PRIVACY:
        raise _error(422, "Gizlilik seçimi geçersiz.", "INVALID_PRIVACY")
    if post_type not in _ALLOWED_POST_TYPES:
        raise _error(422, "Paylaşım türü geçersiz.", "INVALID_POST_TYPE")
    if text_style not in _ALLOWED_TEXT_STYLES:
        raise _error(422, "Yazı kartı teması geçersiz.", "INVALID_TEXT_CARD_STYLE")
    if entry_format not in {"post", "journal"}:
        raise _error(422, "Yazı kaydı türü geçersiz.", "INVALID_ENTRY_FORMAT")

    tags = _tag_list(payload.get("tags", []), private=privacy == "private")
    if entry_format != "journal" and privacy != "private":
        for text_value in (title, body, *tags):
            enforce_text_moderation(text_value, "memory")
    if entry_format == "journal":
        if (
            media_type != "text"
            or post_type != "memory"
            or privacy != "private"
            or not body.strip()
            or payload.get("lat") is not None
            or payload.get("lng") is not None
            or str(payload.get("media_url", "")).strip()
        ):
            raise _error(422, "Günlük kaydı yalnızca özel, konumsuz ve metin tabanlı olmalı.", "INVALID_JOURNAL_ENTRY")
        lat = lng = accuracy = captured_at = None
        expires_at = None
    else:
        location = validate_current_world_location(payload)
        lat = location["lat"]
        lng = location["lng"]
        accuracy = location["location_accuracy"]
        captured_at = location["location_captured_at"]
        expires_at = None
        if post_type == "story":
            expires_at = datetime.now(UTC) + timedelta(hours=24)
        elif payload.get("expires_at"):
            expires_at = _parse_time(payload.get("expires_at"))
            if expires_at is None:
                raise _error(422, "Anı bitiş tarihi geçersiz.", "INVALID_EXPIRY")

    media_url = str(payload.get("media_url", "")).strip()
    if media_url:
        parsed_media_url = urlsplit(media_url)
        if (
            parsed_media_url.scheme not in {"", "http", "https"}
            or parsed_media_url.query
            or parsed_media_url.fragment
        ):
            raise _error(422, "Medya adresi geçersiz.", "INVALID_MEDIA_URL")
        match = re.fullmatch(
            r"/api/media/([a-f0-9]{32}\.(?:jpg|png|webp|mp4|mov|webm|mp3|m4a|aac|wav|ogg|flac))",
            parsed_media_url.path,
        )
        if match is None:
            raise _error(422, "Medya BEN güvenli medya adresine ait değil.", "INVALID_MEDIA_URL")
        # Store only a same-origin API path, never a caller-controlled host.
        media_url = f"/api/media/{match.group(1)}"
        asset = await db.scalar(
            select(MediaAsset)
            .where(
                MediaAsset.owner_id == user.id,
                MediaAsset.stored_name == match.group(1),
                MediaAsset.status == "approved",
            )
            .limit(1)
        )
        if asset is None:
            raise _error(
                422,
                "Bu medya hesabına ait değil veya moderasyon onayı bulunmuyor.",
                "MEDIA_NOT_APPROVED",
            )
        expected_mime = {
            "photo": "image/",
            "video": "video/",
            "music": "audio/",
        }.get(media_type)
        if expected_mime is None or not asset.mime_type.startswith(expected_mime):
            raise _error(422, "Anı türü yüklenen medya ile eşleşmiyor.", "MEDIA_TYPE_MISMATCH")
    elif media_type in {"photo", "video", "music"}:
        raise _error(422, "Bu anı türü için onaylı medya yüklemesi gerekli.", "MEDIA_REQUIRED")

    memory = Memory(
        user_id=user.id,
        client_id=client_id or None,
        title=title,
        body=body,
        lat=lat,
        lng=lng,
        location_accuracy=accuracy,
        location_captured_at=captured_at,
        media_type=media_type,
        privacy=privacy,
        post_type=post_type,
        expires_at=expires_at,
        media_url=media_url,
        tags=json.dumps(tags, ensure_ascii=False, separators=(",", ":")),
        text_card_style=text_style,
        entry_format=entry_format,
    )
    db.add(memory)
    try:
        await db.commit()
        await db.refresh(memory)
    except IntegrityError:
        await db.rollback()
        if client_id:
            existing_id = await db.scalar(
                select(Memory.id).where(Memory.user_id == user.id, Memory.client_id == client_id).limit(1)
            )
            if existing_id:
                return {"ok": True, "id": int(existing_id), "deduplicated": True}
        raise _error(409, "Anı kaydı çakıştı. Tekrar dene.", "MEMORY_CREATE_CONFLICT") from None
    return {"ok": True, "id": memory.id, "deduplicated": False}


@router.post("/memories/{memory_id:int}/edit", tags=["memories"])
async def update_memory(
    memory_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    memory = await db.scalar(
        select(Memory).where(Memory.id == memory_id, Memory.user_id == user.id).limit(1)
    )
    if memory is None:
        raise _error(404, "Anı bulunamadı veya düzenleme yetkin yok.", "MEMORY_NOT_FOUND")

    title = str(payload.get("title", "")).strip()
    body = str(payload.get("body", "")).strip()
    privacy = str(payload.get("privacy", "public"))
    style = str(payload.get("text_card_style", memory.text_card_style)).strip().lower()
    if not title or len(title) > 160 or len(body) > 10000:
        raise _error(422, "Anı başlığı veya metni geçersiz.", "INVALID_MEMORY")
    if privacy not in _ALLOWED_PRIVACY:
        raise _error(422, "Gizlilik seçimi geçersiz.", "INVALID_PRIVACY")
    if style not in _ALLOWED_TEXT_STYLES:
        raise _error(422, "Yazı kartı teması geçersiz.", "INVALID_TEXT_CARD_STYLE")
    tags = _tag_list(payload.get("tags", []), private=privacy == "private")
    if memory.entry_format != "journal" and privacy != "private":
        for text_value in (title, body, *tags):
            enforce_text_moderation(text_value, "memory")

    memory.title = title
    memory.body = body
    memory.privacy = "private" if memory.entry_format == "journal" else privacy
    memory.tags = json.dumps(tags, ensure_ascii=False, separators=(",", ":"))
    memory.text_card_style = style
    await db.commit()
    return {"ok": True, "updated": True, "id": memory_id}


@router.delete("/memories/{memory_id:int}", tags=["memories"])
async def delete_memory(
    memory_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    memory = await db.scalar(
        select(Memory).where(Memory.id == memory_id, Memory.user_id == user.id).limit(1)
    )
    if memory is None:
        raise _error(404, "Anı bulunamadı veya silme yetkin yok.", "MEMORY_NOT_FOUND")
    media_url = memory.media_url
    await db.delete(memory)
    await db.commit()
    if media_url:
        await _cleanup_unreferenced_media(db, media_url)
    return {"ok": True}


@router.post("/memories/{memory_id:int}/{action}", tags=["memories"])
async def toggle_reaction(
    memory_id: int,
    action: str,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    if action not in {"like", "save"}:
        raise _error(404, "Endpoint bulunamadı", "ENDPOINT_NOT_FOUND")
    visible = await db.scalar(
        select(Memory.id).where(
            Memory.id == memory_id,
            _visible_clause(user.id),
        ).limit(1)
    )
    if visible is None:
        raise _error(404, "Anı bulunamadı veya etkileşim yetkin yok.", "MEMORY_NOT_FOUND")

    model = MemoryLike if action == "like" else MemorySave
    row = await db.get(model, {"memory_id": memory_id, "user_id": user.id})
    if row is None:
        db.add(model(memory_id=memory_id, user_id=user.id))
        active = True
    else:
        await db.delete(row)
        active = False
    await db.commit()
    count = await db.scalar(
        select(func.count()).select_from(model).where(model.memory_id == memory_id)
    ) or 0
    return {"ok": True, "active": active, "count": int(count)}
