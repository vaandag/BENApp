from datetime import UTC, datetime
import re
from typing import Any

from fastapi import APIRouter, Depends, Header, HTTPException, Request
from sqlalchemy import and_, delete, exists, func, insert, literal, not_, or_, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import aliased

from app.database import get_db
from app.config import get_settings
from app.models.connect import AdminAnnouncement, Notification, NotificationDevice, NotificationPushDelivery
from app.models.identity import User
from app.models.memory import Memory, MemoryLike
from app.models.social import Comment, CommentLike, Follow, UserBlock
from app.services.rate_limits import enforce_rate_limit
from app.services.content_filter import enforce_text_moderation
from app.services.push_notifications import PushConfigurationError, encrypt_push_token, push_token_digest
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


async def _notification_json_with_legacy_target(
    db: AsyncSession,
    user_id: int,
    row: Notification,
) -> dict[str, Any]:
    """Resolve legacy notification destinations only when a unique event matches."""
    payload = _notification_json(row)
    if row.target_id is not None and row.target_id > 0:
        return payload

    actor_id = int(row.actor_user_id or 0)
    created_at = row.created_at
    notification_type = (row.type or "").strip().lower()
    if actor_id <= 0 or created_at is None:
        return payload

    active_memory = or_(Memory.expires_at.is_(None), Memory.expires_at > datetime.now(UTC))
    visible_memory = or_(
        Memory.privacy == "public",
        Memory.user_id == user_id,
        and_(
            Memory.privacy == "followers",
            exists().where(
                Follow.follower_id == user_id,
                Follow.following_id == Memory.user_id,
            ),
        ),
    )
    not_blocked = not_(
        exists().where(
            or_(
                and_(UserBlock.blocker_id == user_id, UserBlock.blocked_id == Memory.user_id),
                and_(UserBlock.blocker_id == Memory.user_id, UserBlock.blocked_id == user_id),
            )
        )
    )

    candidates = []
    if notification_type in {"like", "post_like", "memory_like"}:
        statement = (
            select(Memory.id.label("memory_id"), literal(None).label("comment_id"))
            .join(MemoryLike, MemoryLike.memory_id == Memory.id)
            .where(
                MemoryLike.user_id == actor_id,
                Memory.user_id == user_id,
                MemoryLike.created_at == created_at,
                active_memory,
            )
            .distinct()
        )
        candidates = (await db.execute(statement)).all()
    elif notification_type == "comment":
        statement = (
            select(Comment.memory_id.label("memory_id"), Comment.id.label("comment_id"))
            .join(Memory, Memory.id == Comment.memory_id)
            .where(
                Comment.user_id == actor_id,
                Memory.user_id == user_id,
                Comment.parent_comment_id.is_(None),
                Comment.updated_at == created_at,
                active_memory,
            )
            .distinct()
        )
        candidates = (await db.execute(statement)).all()
    elif notification_type == "comment_reply":
        parent = aliased(Comment)
        statement = (
            select(Comment.memory_id.label("memory_id"), Comment.id.label("comment_id"))
            .join(parent, parent.id == Comment.parent_comment_id)
            .join(Memory, Memory.id == Comment.memory_id)
            .where(
                Comment.user_id == actor_id,
                parent.user_id == user_id,
                Comment.parent_comment_id.is_not(None),
                Comment.updated_at == created_at,
                active_memory,
                visible_memory,
                not_blocked,
            )
            .distinct()
        )
        candidates = (await db.execute(statement)).all()
    elif notification_type == "comment_like":
        statement = (
            select(Comment.memory_id.label("memory_id"), Comment.id.label("comment_id"))
            .join(CommentLike, CommentLike.comment_id == Comment.id)
            .join(Memory, Memory.id == Comment.memory_id)
            .where(
                CommentLike.user_id == actor_id,
                Comment.user_id == user_id,
                CommentLike.created_at == created_at,
                active_memory,
                visible_memory,
                not_blocked,
            )
            .distinct()
        )
        candidates = (await db.execute(statement)).all()

    memory_ids = {int(candidate.memory_id) for candidate in candidates if candidate.memory_id}
    if len(memory_ids) != 1:
        return payload

    payload["target_type"] = "memory"
    payload["target_id"] = next(iter(memory_ids))
    comment_ids = {
        int(candidate.comment_id)
        for candidate in candidates
        if candidate.comment_id is not None
    }
    if len(comment_ids) == 1:
        payload["target_comment_id"] = next(iter(comment_ids))
    return payload




def _admin_ids() -> set[int]:
    return {
        int(item.strip())
        for item in get_settings().admin_user_ids.split(",")
        if item.strip().isdigit() and int(item.strip()) > 0
    }


async def _require_admin(authorization: str | None, db: AsyncSession) -> User:
    user = await _require_user(db, authorization)
    if user.id not in _admin_ids():
        raise HTTPException(403, detail={"message": "Yönetici yetkisi gerekli.", "code": "ADMIN_REQUIRED"})
    return user


@router.get("/admin/users", tags=["connect-admin"])
async def admin_search_users(
    q: str = "",
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    admin = await _require_admin(authorization, db)
    await enforce_rate_limit(db, f"admin-user-search:{admin.id}", limit=120, window_seconds=3600)
    query = q.strip()
    if len(query) < 2 or len(query) > 40:
        return []
    rows = (await db.execute(
        select(User.id, User.username, User.avatar_url)
        .where(User.username.ilike(f"%{query}%"))
        .order_by(User.username.asc(), User.id.asc())
        .limit(30)
    )).all()
    return [{"id": row.id, "username": row.username, "avatar_url": row.avatar_url} for row in rows]


@router.get("/admin/notifications", tags=["connect-admin"])
async def admin_announcement_history(
    limit: int = 50,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    admin = await _require_admin(authorization, db)
    await enforce_rate_limit(db, f"admin-announcement-history:{admin.id}", limit=120, window_seconds=3600)
    bounded = max(1, min(100, limit))
    target_user = aliased(User)
    rows = (await db.execute(
        select(
            AdminAnnouncement,
            User.username.label("admin_username"),
            User.avatar_url.label("admin_avatar_url"),
            target_user.username.label("target_username"),
        )
        .outerjoin(User, User.id == AdminAnnouncement.admin_user_id)
        .outerjoin(target_user, target_user.id == AdminAnnouncement.target_user_id)
        .order_by(AdminAnnouncement.id.desc())
        .limit(bounded)
    )).all()
    return [{
        "id": row[0].id,
        "audience": row[0].audience,
        "target_user_id": row[0].target_user_id,
        "title": row[0].title,
        "body": row[0].body,
        "recipient_count": row[0].recipient_count,
        "created_at": row[0].created_at.isoformat() if row[0].created_at else None,
        "admin_username": row.admin_username,
        "admin_avatar_url": row.admin_avatar_url,
        "target_username": row.target_username,
    } for row in rows]


@router.post("/admin/notifications", tags=["connect-admin"])
async def send_admin_announcement(
    payload: dict[str, Any],
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    admin = await _require_admin(authorization, db)
    await enforce_rate_limit(db, f"admin-announcements:{admin.id}", limit=20, window_seconds=3600)
    audience = str(payload.get("audience", "")).strip().lower()
    title = str(payload.get("title", "")).strip()
    body = str(payload.get("body", "")).strip()
    target_id = payload.get("user_id")
    try:
        target_user_id = int(target_id) if target_id not in (None, "") else None
    except (TypeError, ValueError):
        target_user_id = None
    if audience not in {"all", "user"}:
        raise HTTPException(422, detail={"message": "Geçersiz bildirim hedefi.", "code": "INVALID_ANNOUNCEMENT"})
    if not title or len(title.encode("utf-8")) > 200 or not body or len(body.encode("utf-8")) > 3000:
        raise HTTPException(422, detail={"message": "Başlık ve mesaj zorunlu. Başlık en fazla 200, mesaj 3000 bayt olabilir.", "code": "INVALID_ANNOUNCEMENT"})
    if audience == "user":
        if target_user_id is None or target_user_id <= 0 or await db.get(User, target_user_id) is None:
            raise HTTPException(404, detail={"message": "Seçilen kullanıcı bulunamadı.", "code": "USER_NOT_FOUND"})
    else:
        target_user_id = None
    enforce_text_moderation(title, "admin announcement title")
    enforce_text_moderation(body, "admin announcement body")
    announcement = AdminAnnouncement(
        admin_user_id=admin.id,
        audience=audience,
        target_user_id=target_user_id,
        title=title,
        body=body,
        recipient_count=0,
    )
    db.add(announcement)
    await db.flush()
    notification_text = f"{title}\n{body}"
    if audience == "all":
        statement = insert(Notification).from_select(
            ["user_id", "type", "text", "target_type", "target_id", "actor_user_id"],
            select(
                User.id,
                literal("announcement"),
                literal(notification_text),
                literal("announcement"),
                literal(announcement.id),
                literal(admin.id),
            ),
        )
    else:
        statement = insert(Notification).values(
            user_id=target_user_id,
            type="announcement",
            text=notification_text,
            target_type="announcement",
            target_id=announcement.id,
            actor_user_id=admin.id,
        )
    result = await db.execute(statement)
    recipient_count = int(result.rowcount or 0)
    announcement.recipient_count = recipient_count
    await db.commit()
    return {
        "sent": True,
        "announcement_id": announcement.id,
        "recipient_count": recipient_count,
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
        "items": [
            await _notification_json_with_legacy_target(db, user.id, row)
            for row in visible
        ],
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
    return [
        await _notification_json_with_legacy_target(db, user.id, row)
        for row in rows
    ]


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


@router.get("/admin/notifications/push-deliveries", tags=["connect-admin"])
async def admin_push_delivery_history(
    status: str = "all",
    limit: int = 100,
    before_id: int | None = None,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    admin = await _require_admin(authorization, db)
    await enforce_rate_limit(
        db,
        f"admin-push-deliveries:{admin.id}",
        limit=120,
        window_seconds=3600,
    )
    if status not in {"all", "pending", "accepted", "failed", "skipped"}:
        raise HTTPException(
            422,
            detail={"message": "Push teslimat durumu geçersiz.", "code": "INVALID_PUSH_STATUS"},
        )
    bounded = max(1, min(200, limit))
    conditions = []
    if status != "all":
        conditions.append(NotificationPushDelivery.status == status)
    if before_id is not None:
        if before_id <= 0:
            raise HTTPException(
                422,
                detail={"message": "Push teslimat imleci geçersiz.", "code": "INVALID_PUSH_CURSOR"},
            )
        conditions.append(NotificationPushDelivery.id < before_id)

    rows = (
        await db.execute(
            select(
                NotificationPushDelivery,
                NotificationDevice.user_id.label("user_id"),
                NotificationDevice.platform.label("platform"),
                NotificationDevice.label.label("device_label"),
                Notification.type.label("notification_type"),
                Notification.target_type.label("target_type"),
                Notification.target_id.label("target_id"),
            )
            .join(NotificationDevice, NotificationDevice.id == NotificationPushDelivery.device_id)
            .join(Notification, Notification.id == NotificationPushDelivery.notification_id)
            .where(*conditions)
            .order_by(NotificationPushDelivery.id.desc())
            .limit(bounded)
        )
    ).all()
    items = []
    for row in rows:
        delivery = row[0]
        items.append({
            "id": delivery.id,
            "notification_id": delivery.notification_id,
            "user_id": row.user_id,
            "platform": row.platform,
            "device_label": row.device_label,
            "provider": delivery.provider,
            "status": delivery.status,
            "attempts": delivery.attempts,
            "provider_message_id": delivery.provider_message_id,
            "last_error": delivery.last_error,
            "notification_type": row.notification_type,
            "target_type": row.target_type,
            "target_id": row.target_id,
            "last_attempt_at": delivery.last_attempt_at.isoformat() if delivery.last_attempt_at else None,
            "provider_accepted_at": delivery.accepted_at.isoformat() if delivery.accepted_at else None,
            "created_at": delivery.created_at.isoformat() if delivery.created_at else None,
        })
    return {
        "items": items,
        "next_cursor": items[-1]["id"] if len(items) == bounded else None,
    }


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
    has_push_fid = "push_fid" in payload
    if has_push_fid and "push_token" in payload:
        raise HTTPException(
            422,
            detail={"message": "Aynı cihaz kaydında yalnızca bir push hedefi gönderilebilir.", "code": "MULTIPLE_PUSH_TARGETS"},
        )
    raw_push_target = payload.get("push_fid") if has_push_fid else payload.get("push_token")
    push_provider = str(payload.get("push_provider", "")).strip().lower()
    push_token_type = ""
    if not _DEVICE_ID_RE.fullmatch(device_id):
        raise HTTPException(422, detail={"message": "Cihaz kimliği geçersiz.", "code": "INVALID_DEVICE_ID"})
    if platform not in {"ios", "android"}:
        raise HTTPException(422, detail={"message": "Platform ios veya android olmalı.", "code": "INVALID_PLATFORM"})
    if len(label) > 80:
        raise HTTPException(422, detail={"message": "Cihaz adı çok uzun.", "code": "INVALID_DEVICE_LABEL"})

    encrypted_token: str | None = None
    token_hash: str | None = None
    if has_push_fid:
        if not isinstance(raw_push_target, str) or not raw_push_target.strip():
            raise HTTPException(422, detail={"message": "Firebase Installation ID geçersiz.", "code": "INVALID_PUSH_FID"})
        if push_provider not in {"", "fcm"}:
            raise HTTPException(422, detail={"message": "Firebase Installation ID yalnızca FCM ile kullanılabilir.", "code": "INVALID_PUSH_PROVIDER"})
        if not (push_provider := "fcm"):
            raise HTTPException(422, detail={"message": "Push sağlayıcısı geçersiz.", "code": "INVALID_PUSH_PROVIDER"})
        push_token_type = "fcm_fid"
    elif raw_push_target is not None:
        if not isinstance(raw_push_target, str) or not raw_push_target.strip():
            raise HTTPException(422, detail={"message": "Push token geçersiz.", "code": "INVALID_PUSH_TOKEN"})
        if not push_provider:
            push_provider = "apns" if platform == "ios" else "fcm"
        if push_provider not in {"fcm", "apns"} or (push_provider == "apns" and platform != "ios"):
            raise HTTPException(422, detail={"message": "Push sağlayıcısı platformla uyumlu değil.", "code": "INVALID_PUSH_PROVIDER"})
        push_token_type = str(payload.get("push_token_type", "")).strip().lower()
        if not push_token_type:
            push_token_type = "fcm_token" if push_provider == "fcm" else "apns_token"
        valid_types = {"fcm_token"} if push_provider == "fcm" else {"apns_token"}
        if push_token_type not in valid_types:
            raise HTTPException(422, detail={"message": "Push hedef tipi sağlayıcıyla uyumlu değil.", "code": "INVALID_PUSH_TOKEN_TYPE"})
    elif "push_provider" in payload and push_provider not in {"", "fcm", "apns"}:
        raise HTTPException(422, detail={"message": "Push sağlayıcısı geçersiz.", "code": "INVALID_PUSH_PROVIDER"})

    if raw_push_target is not None:
        try:
            encrypted_token = encrypt_push_token(raw_push_target)
            token_hash = push_token_digest(raw_push_target)
        except PushConfigurationError:
            raise HTTPException(
                503,
                detail={
                    "message": "Cihaz push hedefi şifreleme anahtarı sunucuda yapılandırılmadı.",
                    "code": "PUSH_TOKEN_ENCRYPTION_UNAVAILABLE",
                },
            ) from None
        except ValueError:
            raise HTTPException(422, detail={"message": "Push token geçersiz.", "code": "INVALID_PUSH_TOKEN"}) from None

    existing = await db.scalar(
        select(NotificationDevice).where(NotificationDevice.device_id == device_id).limit(1)
    )
    if token_hash is not None:
        token_owner = await db.scalar(
            select(NotificationDevice).where(NotificationDevice.push_token_hash == token_hash).limit(1)
        )
        if token_owner is not None and (existing is None or token_owner.id != existing.id):
            token_owner.push_provider = None
            token_owner.push_token_type = None
            token_owner.push_token_hash = None
            token_owner.push_token_encrypted = None

    if existing is None:
        db.add(
            NotificationDevice(
                user_id=user.id,
                device_id=device_id,
                platform=platform,
                label=label,
                push_provider=push_provider if encrypted_token else None,
                push_token_type=push_token_type if encrypted_token else None,
                push_token_hash=token_hash,
                push_token_encrypted=encrypted_token,
            )
        )
    else:
        # A device can move to a different signed-in account, but queued
        # notifications belong to the previous account and must never follow it.
        if existing.user_id != user.id:
            await db.execute(
                NotificationPushDelivery.__table__.update()
                .where(
                    NotificationPushDelivery.device_id == existing.id,
                    NotificationPushDelivery.status == "pending",
                )
                .values(
                    status="skipped",
                    last_error="device_account_changed",
                )
            )
        existing.user_id = user.id
        existing.platform = platform
        existing.label = label
        existing.enabled = True
        existing.last_seen_at = datetime.now(UTC)
        if encrypted_token is not None:
            existing.push_provider = push_provider
            existing.push_token_type = push_token_type
            existing.push_token_hash = token_hash
            existing.push_token_encrypted = encrypted_token
        elif payload.get("clear_push_token") is True:
            existing.push_provider = None
            existing.push_token_type = None
            existing.push_token_hash = None
            existing.push_token_encrypted = None
    await db.commit()
    return {
        "ok": True,
        "registered": True,
        "platform": platform,
        "push_enabled": encrypted_token is not None or (
            existing is not None and existing.push_token_encrypted is not None
        ),
    }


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
        row.push_provider = None
        row.push_token_type = None
        row.push_token_hash = None
        row.push_token_encrypted = None
        await db.commit()
    return {"ok": True, "unregistered": row is not None}
