from datetime import UTC, datetime
from typing import Any

from fastapi import APIRouter, Body, Depends, Header, HTTPException, Query
from sqlalchemy import and_, exists, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.routes.memories import _require_user
from app.database import get_db
from app.models.identity import User
from app.models.regions import RegionalMessage, RegionalRoom
from app.models.social import UserBlock
from app.services.content_filter import enforce_text_moderation
from app.services.rate_limits import enforce_rate_limit

router = APIRouter()


def _error(status: int, message: str, code: str) -> HTTPException:
    return HTTPException(status_code=status, detail={"message": message, "code": code})


def _blocked(viewer_id: int):
    return exists(
        select(UserBlock.blocker_id).where(
            or_(
                and_(UserBlock.blocker_id == viewer_id, UserBlock.blocked_id == RegionalMessage.user_id),
                and_(UserBlock.blocker_id == RegionalMessage.user_id, UserBlock.blocked_id == viewer_id),
            )
        )
    )


@router.get("/regional/messages", tags=["connect"])
async def list_regional_messages(
    room_id: int = Query(..., gt=0),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"regional-read-user:{user.id}", limit=900, window_seconds=3600)
    room = await db.get(RegionalRoom, room_id)
    if room is None:
        raise _error(404, "Bölgesel BEN odası bulunamadı.", "REGIONAL_ROOM_NOT_FOUND")
    rows = (await db.execute(
        select(
            RegionalMessage,
            User.username.label("username"),
            User.avatar_url.label("avatar_url"),
        )
        .join(User, User.id == RegionalMessage.user_id)
        .where(RegionalMessage.room_id == room_id, ~_blocked(user.id))
        .order_by(RegionalMessage.id.desc())
        .limit(100)
    )).all()
    items = []
    for row in reversed(rows):
        message: RegionalMessage = row[0]
        items.append({
            "id": message.id,
            "room_id": message.room_id,
            "user_id": message.user_id,
            "body": message.body,
            "created_at": message.created_at.isoformat() if message.created_at else None,
            "username": row.username,
            "avatar_url": row.avatar_url,
        })
    return items


@router.post("/regional/messages", tags=["connect"])
async def send_regional_message(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"regional-send-user:{user.id}", limit=180, window_seconds=3600)
    try:
        room_id = int(payload.get("room_id", 0))
    except (TypeError, ValueError):
        room_id = 0
    body = str(payload.get("body", "")).strip()
    if room_id <= 0 or not body or len(body) > 2000:
        raise _error(422, "Geçerli oda ve mesaj gerekli.", "INVALID_REGIONAL_MESSAGE")
    if await db.get(RegionalRoom, room_id) is None:
        raise _error(404, "Bölgesel BEN odası bulunamadı.", "REGIONAL_ROOM_NOT_FOUND")
    await enforce_text_moderation(db, body, context="regional chat")
    row = RegionalMessage(room_id=room_id, user_id=user.id, body=body)
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return {"ok": True, "id": row.id}
