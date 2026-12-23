from datetime import UTC, datetime
import re
from typing import Any

from fastapi import APIRouter, Depends, Header, HTTPException, Request
from sqlalchemy import and_, delete, exists, func, not_, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.connect import Notification, NotificationDevice
from app.models.identity import User
from app.models.social import UserBlock
from app.services.rate_limits import enforce_rate_limit
from app.api.routes.memories import _require_user

router = APIRouter()
_DEVICE_ID_RE = re.compile(r"^[A-Za-z0-9._:-]{12,128}$")


def _blocked_by_actor(user_id: int, actor_id):
    return exists().where(
        or_(
            and_(UserBlock.blocker_id == user_id, UserBlock.blocked_id == actor_id),
            and_(UserBlock.blocker_id == actor_id, UserBlock.blocked_id == user_id),
        )
    )


def _notification_json(row: Notification) -> dict[str, Any]:
    return {
        "id": row.id,
        "type": row.type,
        "text": row.text,
        "is_read": bool(row.is_read),
        "created_at": row.created_at.isoformat() if row.created_at else None,
        "target_type": row.target_type,
        "target_id": row.target_id,
        "actor_user_id": row.actor_user_id,
        "target_comment_id": row.target_comment_id,
    }


@router.get("/notifications/unread-count", tags=["connect"])
async def unread_count(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, int]:
    user = await _require_user(db, authorization)
    count = await db.scalar(
        select(func.count())
        .select_from(Notification)
        .where(
            Notification.user_id == user.id,
            Notification.is_read.is_(False),
            or_(Notification.actor_user_id.is_(None), not_(_blocked_by_actor(user.id, Notification.actor_user_id))),
        )
    ) or 0
    return {"count": int(count)}


@router.get("/notifications/feed", tags=["connect"])
async def notification_feed(
    request: Request,
    after_id: int = 0,
    limit: int = 30,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"notification-feed:{user.id}", limit=240, window_seconds=3600)
    if after_id < 0:
        raise HTTPException(422, detail={"message": "Bildirim imleci geçersiz.", "code": "INVALID_NOTIFICATION_CURSOR"})
    limit = max(1, min(100, limit))
    raw_rows = (
        await db.scalars(
            select(Notification)
            .where(Notification.user_id == user.id, Notification.id > after_id)
            .order_by(Notification.id.asc())
            .limit(limit)
        )
    ).all()
    next_cursor = raw_rows[-1].id if raw_rows else after_id
    visible = [
        row for row in raw_rows
        if row.actor_user_id is None or not await db.scalar(select(_blocked_by_actor(user.id, row.actor_user_id)))
    ]
    count = await db.scalar(
        select(func.count()).select_from(Notification).where(
            Notification.user_id == user.id,
            Notification.is_read.is_(False),
            or_(Notification.actor_user_id.is_(None), not_(_blocked_by_actor(user.id, Notification.actor_user_id))),
        )
    ) or 0
    return {
        "items": [_notification_json(row) for row in visible],
        "next_cursor": next_cursor,
        "unread_count": int(count),
    }


@router.get("/notifications", tags=["connect"])
async def list_notifications(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    user = await _require_user(db, authorization)
    rows = (
        await db.scalars(
            select(Notification)
            .where(
                Notification.user_id == user.id,
                or_(Notification.actor_user_id.is_(None), not_(_blocked_by_actor(user.id, Notification.actor_user_id))),
            )
            .order_by(Notification.id.desc())
            .limit(100)
        )
    ).all()
    return [_notification_json(row) for row in rows]


@router.post("/notifications/{notification_id:int}/read", tags=["connect"])
async def mark_notification_read(
    notification_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    row = await db.scalar(
        select(Notification).where(Notification.id == notification_id, Notification.user_id == user.id)
    )
    visible = row is not None and (
        row.actor_user_id is None
        or not bool(await db.scalar(select(_blocked_by_actor(user.id, row.actor_user_id))))
    )
    if visible:
        row.is_read = True
        await db.commit()
    return {"ok": True, "read": bool(visible)}


@router.post("/notifications/read", tags=["connect"])
async def mark_all_notifications_read(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    await db.execute(
        Notification.__table__.update()
        .where(
            Notification.user_id == user.id,
            Notification.is_read.is_(False),
            or_(Notification.actor_user_id.is_(None), not_(_blocked_by_actor(user.id, Notification.actor_user_id))),
        )
        .values(is_read=True)
    )
    await db.commit()
    return {"ok": True}


@router.delete("/notifications/{notification_id:int}", tags=["connect"])
async def delete_notification(
    notification_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    result = await db.execute(
        delete(Notification).where(
            Notification.id == notification_id,
            Notification.user_id == user.id,
        )
    )
    await db.commit()
    return {"ok": True, "deleted": bool(result.rowcount)}


@router.post("/notifications/devices/register", tags=["connect"])
async def register_notification_device(
    payload: dict[str, Any],
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"notification-device:{user.id}", limit=30, window_seconds=3600)
    device_id = str(payload.get("device_id", "")).strip()
    platform = str(payload.get("platform", "")).strip().lower()
    label = str(payload.get("label", "")).strip()
    if not _DEVICE_ID_RE.fullmatch(device_id):
        raise HTTPException(422, detail={"message": "Cihaz kimliği geçersiz.", "code": "INVALID_DEVICE_ID"})
    if platform not in {"ios", "android"}:
        raise HTTPException(422, detail={"message": "Platform ios veya android olmalı.", "code": "INVALID_PLATFORM"})
    if len(label) > 80:
        raise HTTPException(422, detail={"message": "Cihaz adı çok uzun.", "code": "INVALID_DEVICE_LABEL"})
    existing = await db.scalar(select(NotificationDevice).where(NotificationDevice.device_id == device_id).limit(1))
    if existing is not None and existing.user_id != user.id:
        raise HTTPException(409, detail={"message": "Cihaz başka bir hesaba kayıtlı.", "code": "DEVICE_ALREADY_REGISTERED"})
    if existing is None:
        db.add(NotificationDevice(user_id=user.id, device_id=device_id, platform=platform, label=label))
    else:
        existing.platform = platform
        existing.label = label
        existing.enabled = True
        existing.last_seen_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True, "registered": True, "platform": platform}


@router.post("/notifications/devices/unregister", tags=["connect"])
async def unregister_notification_device(
    payload: dict[str, Any],
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    device_id = str(payload.get("device_id", "")).strip()
    if not device_id:
        raise HTTPException(422, detail={"message": "Cihaz kimliği gerekli.", "code": "INVALID_DEVICE_ID"})
    row = await db.scalar(
        select(NotificationDevice).where(
            NotificationDevice.user_id == user.id,
            NotificationDevice.device_id == device_id,
        )
    )
    if row is not None:
        row.enabled = False
        await db.commit()
    return {"ok": True, "unregistered": row is not None}
