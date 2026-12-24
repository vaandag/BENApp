from datetime import UTC, datetime
from typing import Any

from fastapi import APIRouter, Body, Depends, Header, HTTPException, Request
from sqlalchemy import and_, case, exists, func, not_, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.connect import Message, Notification
from app.models.identity import User
from app.models.social import UserBlock
from app.services.content_filter import enforce_text_moderation
from app.services.rate_limits import enforce_rate_limit
from app.api.routes.memories import _require_user

router = APIRouter()


def _error(status_code: int, message: str, code: str) -> HTTPException:
    return HTTPException(status_code=status_code, detail={"message": message, "code": code})


def _is_blocked(viewer_id: int, other_id: int):
    return select(UserBlock.blocker_id).where(
        or_(
            and_(UserBlock.blocker_id == viewer_id, UserBlock.blocked_id == other_id),
            and_(UserBlock.blocker_id == other_id, UserBlock.blocked_id == viewer_id),
        )
    ).correlate(None).exists()


def _message_json(message: Message) -> dict[str, Any]:
    return {
        "id": message.id,
        "sender_id": message.sender_id,
        "receiver_id": message.receiver_id,
        "body": message.body,
        "is_read": bool(message.is_read),
        "edited_at": message.edited_at.isoformat() if message.edited_at else None,
        "deleted_at": message.deleted_at.isoformat() if message.deleted_at else None,
        "created_at": message.created_at.isoformat() if message.created_at else None,
    }


@router.get("/messages/conversations", tags=["connect"])
async def list_conversations(
    request: Request,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"message-conversations:{user.id}", limit=120, window_seconds=60)

    other_id = case(
        (Message.sender_id == user.id, Message.receiver_id),
        else_=Message.sender_id,
    ).label("other_user_id")
    latest = (
        select(func.max(Message.id).label("last_message_id"), other_id)
        .where(or_(Message.sender_id == user.id, Message.receiver_id == user.id))
        .group_by(other_id)
        .subquery()
    )
    unread_counts = (
        select(
            Message.sender_id.label("other_user_id"),
            func.count().label("unread_count"),
        )
        .where(
            Message.receiver_id == user.id,
            Message.is_read.is_(False),
            Message.deleted_at.is_(None),
        )
        .group_by(Message.sender_id)
        .subquery()
    )
    rows = (
        await db.execute(
            select(
                User.id.label("user_id"),
                User.username,
                User.avatar_url,
                Message.id.label("last_message_id"),
                Message.body.label("last_message"),
                Message.created_at.label("last_message_at"),
                Message.is_read.label("last_message_read"),
                Message.sender_id.label("sender_id"),
                func.coalesce(unread_counts.c.unread_count, 0).label("unread_count"),
            )
            .join(latest, latest.c.other_user_id == User.id)
            .join(Message, Message.id == latest.c.last_message_id)
            .outerjoin(unread_counts, unread_counts.c.other_user_id == User.id)
            .where(not_(_is_blocked(user.id, User.id)))
            .order_by(Message.id.desc())
        )
    ).all()
    return [
        {
            # Legacy PHP conversation contract consumed by existing Flutter builds.
            "id": row.user_id,
            "username": row.username,
            "avatar_url": row.avatar_url,
            "preview": row.last_message,
            "created_at": row.last_message_at.isoformat() if row.last_message_at else None,
            "sender_id": row.sender_id,
            "is_read": bool(row.last_message_read),
            "unread_count": int(row.unread_count or 0),
            # Explicit aliases retained for newer in-flight clients.
            "user_id": row.user_id,
            "last_message_id": row.last_message_id,
            "last_message": row.last_message,
            "last_message_at": row.last_message_at.isoformat() if row.last_message_at else None,
            "last_message_read": bool(row.last_message_read),
        }
        for row in rows
    ]


@router.get("/messages", tags=["connect"])
async def list_messages(
    request: Request,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"message-list:{user.id}", limit=240, window_seconds=60)
    query = request.query_params
    raw_other = query.get("with_user_id")
    try:
        other_id = int(raw_other) if raw_other not in (None, "") else None
        before_id = int(query.get("before_id", "0") or 0)
        raw_limit = query.get("limit")
        limit = int(raw_limit) if raw_limit not in (None, "") else None
    except ValueError:
        raise _error(422, "Mesaj sayfalama bilgisi geçersiz.", "INVALID_MESSAGE_QUERY") from None

    if before_id < 0 or (limit is not None and not 1 <= limit <= 100):
        raise _error(422, "Mesaj sayfalama bilgisi geçersiz.", "INVALID_MESSAGE_QUERY")
    statement = select(Message)
    if other_id is not None:
        if other_id <= 0 or other_id == user.id:
            raise _error(422, "Geçerli bir konuşma gerekli.", "INVALID_MESSAGE_QUERY")
        target = await db.get(User, other_id)
        if target is None:
            raise _error(404, "Alıcı bulunamadı.", "USER_NOT_FOUND")
        if await db.scalar(select(_is_blocked(user.id, other_id))):
            raise _error(403, "Bu kullanıcıyla mesajlaşma engellendi.", "USER_BLOCKED")
        statement = statement.where(
            or_(
                and_(Message.sender_id == user.id, Message.receiver_id == other_id),
                and_(Message.sender_id == other_id, Message.receiver_id == user.id),
            )
        )
    else:
        statement = statement.where(
            or_(Message.sender_id == user.id, Message.receiver_id == user.id),
            not_(
                exists().where(
                    or_(
                        and_(
                            UserBlock.blocker_id == user.id,
                            UserBlock.blocked_id == case(
                                (Message.sender_id == user.id, Message.receiver_id),
                                else_=Message.sender_id,
                            ),
                        ),
                        and_(
                            UserBlock.blocked_id == user.id,
                            UserBlock.blocker_id == case(
                                (Message.sender_id == user.id, Message.receiver_id),
                                else_=Message.sender_id,
                            ),
                        ),
                    )
                )
            ),
        )
    if before_id > 0:
        statement = statement.where(Message.id < before_id)
    statement = statement.order_by(Message.id.desc())
    if limit is not None:
        statement = statement.limit(limit)
    rows = (await db.scalars(statement)).all()
    return [_message_json(row) for row in reversed(rows)]


@router.post("/messages", tags=["connect"])
async def send_message(
    request: Request,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    try:
        receiver_id = int(payload.get("receiver_id", 0))
    except (TypeError, ValueError):
        receiver_id = 0
    body = str(payload.get("body", "")).strip()
    if receiver_id <= 0 or receiver_id == user.id or not body or len(body.encode("utf-8")) > 5000:
        raise _error(422, "Geçerli bir alıcı ve 1-5000 karakterlik mesaj gerekli.", "INVALID_MESSAGE")
    await enforce_rate_limit(db, f"message-send:{user.id}", limit=120, window_seconds=3600)
    enforce_text_moderation(body, "direct message")
    recipient = await db.get(User, receiver_id)
    if recipient is None:
        raise _error(404, "Alıcı bulunamadı.", "USER_NOT_FOUND")
    if await db.scalar(select(_is_blocked(user.id, receiver_id))):
        raise _error(403, "Bu kullanıcıyla mesajlaşma engellendi.", "USER_BLOCKED")

    message = Message(sender_id=user.id, receiver_id=receiver_id, body=body)
    db.add(message)
    await db.flush()
    preview = body[:120]
    db.add(
        Notification(
            user_id=receiver_id,
            type="message",
            text=f"@{user.username}: {preview}",
            target_type="user",
            target_id=user.id,
            actor_user_id=user.id,
        )
    )
    await db.commit()
    return {"ok": True, "id": message.id}


@router.post("/messages/read", tags=["connect"])
async def mark_messages_read(
    payload: dict[str, Any] = Body(default={}),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    raw_other = payload.get("with_user_id")
    try:
        other_id = int(raw_other) if raw_other not in (None, "") else None
    except (TypeError, ValueError):
        raise _error(422, "Geçerli bir konuşma gerekli.", "INVALID_MESSAGE_QUERY") from None
    if other_id is not None:
        if other_id <= 0 or other_id == user.id:
            raise _error(422, "Geçerli bir konuşma gerekli.", "INVALID_MESSAGE_QUERY")
        if await db.scalar(select(_is_blocked(user.id, other_id))):
            raise _error(403, "Bu kullanıcıyla mesajlaşma engellendi.", "USER_BLOCKED")
        await db.execute(
            Message.__table__.update()
            .where(
                Message.receiver_id == user.id,
                Message.sender_id == other_id,
                Message.is_read.is_(False),
                Message.deleted_at.is_(None),
            )
            .values(is_read=True)
        )
        await db.execute(
            Notification.__table__.update()
            .where(
                Notification.user_id == user.id,
                Notification.type == "message",
                Notification.is_read.is_(False),
                Notification.actor_user_id == other_id,
                Notification.target_type == "user",
                Notification.target_id == other_id,
            )
            .values(is_read=True)
        )
    else:
        await db.execute(
            Message.__table__.update()
            .where(
                Message.receiver_id == user.id,
                Message.is_read.is_(False),
                Message.deleted_at.is_(None),
                not_(_is_blocked(user.id, Message.sender_id)),
            )
            .values(is_read=True)
        )
        await db.execute(
            Notification.__table__.update()
            .where(
                Notification.user_id == user.id,
                Notification.type == "message",
                Notification.is_read.is_(False),
                Notification.actor_user_id.is_not(None),
                not_(_is_blocked(user.id, Notification.actor_user_id)),
            )
            .values(is_read=True)
        )
    await db.commit()
    return {"ok": True}


@router.post("/messages/{message_id:int}/edit", tags=["connect"])
async def edit_message(
    message_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    message = await db.get(Message, message_id)
    if message is None or message.sender_id != user.id or message.deleted_at is not None:
        raise _error(404, "Mesaj bulunamadı veya düzenleme yetkin yok.", "MESSAGE_NOT_FOUND")
    body = str(payload.get("body", "")).strip()
    if not body or len(body.encode("utf-8")) > 5000:
        raise _error(422, "Mesaj 1-5000 karakter arasında olmalı.", "INVALID_MESSAGE")
    enforce_text_moderation(body, "direct message")
    message.body = body
    message.edited_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True}


@router.delete("/messages/{message_id:int}", tags=["connect"])
async def delete_message(
    message_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    message = await db.get(Message, message_id)
    if message is None or message.sender_id != user.id or message.deleted_at is not None:
        raise _error(404, "Mesaj bulunamadı veya silme yetkin yok.", "MESSAGE_NOT_FOUND")
    message.body = "Bu mesaj silindi"
    message.deleted_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True}
