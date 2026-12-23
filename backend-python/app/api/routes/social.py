from datetime import UTC, datetime
import re
from typing import Any
from urllib.parse import urlsplit

from fastapi import APIRouter, Body, Depends, Header, HTTPException, Request
from sqlalchemy import and_, delete, exists, func, not_, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.routes.memories import _optional_user_id, _require_user, _visible_clause
from app.database import get_db
from app.models.connect import LiveRoom, MediaAsset, Notification
from app.models.identity import User
from app.models.memory import Memory
from app.models.world import WorldEvent, WorldEventChatMessage
from app.models.social import (
    Comment,
    CommentLike,
    ContentReport,
    Follow,
    UserBlock,
    UserPrivacySettings,
)
from app.services.content_filter import enforce_text_moderation
from app.services.rate_limits import enforce_rate_limit

router = APIRouter()

_ALLOWED_REPORT_TYPES = {"user", "memory", "comment", "live", "world_event", "world_event_chat_message"}
_ALLOWED_REPORT_REASONS = {
    "spam", "harassment", "hate", "nudity", "violence",
    "self_harm", "false_information", "copyright", "other",
}
_USERNAME_RE = re.compile(r"^.{3,64}$", re.UNICODE)


def _error(status_code: int, message: str, code: str) -> HTTPException:
    return HTTPException(status_code=status_code, detail={"message": message, "code": code})


def _blocked_clause(viewer_id: int, target_user_id):
    if viewer_id <= 0:
        return True
    return not_(
        exists(
            select(UserBlock.blocker_id).where(
                or_(
                    and_(UserBlock.blocker_id == viewer_id, UserBlock.blocked_id == target_user_id),
                    and_(UserBlock.blocker_id == target_user_id, UserBlock.blocked_id == viewer_id),
                )
            )
        )
    )


async def _notify(
    db: AsyncSession,
    *,
    recipient_id: int,
    actor_id: int,
    event_type: str,
    message: str,
    target_type: str,
    target_id: int,
    target_comment_id: int | None = None,
) -> None:
    if recipient_id <= 0 or actor_id <= 0 or recipient_id == actor_id:
        return
    db.add(
        Notification(
            user_id=recipient_id,
            type=event_type,
            text=message,
            target_type=target_type,
            target_id=target_id,
            actor_user_id=actor_id,
            target_comment_id=target_comment_id,
        )
    )


def _user_public(user: User) -> dict[str, Any]:
    return {
        "id": user.id,
        "username": user.username,
        "xp": user.xp,
        "bio": user.bio,
        "avatar_url": user.avatar_url,
        "bio_font": user.bio_font,
        "bio_color": user.bio_color,
        "created_at": user.created_at.isoformat() if user.created_at else None,
    }


async def _relationship_counts(db: AsyncSession, user_id: int) -> tuple[int, int]:
    followers = await db.scalar(
        select(func.count()).select_from(Follow).where(Follow.following_id == user_id)
    ) or 0
    following = await db.scalar(
        select(func.count()).select_from(Follow).where(Follow.follower_id == user_id)
    ) or 0
    return int(followers), int(following)


@router.get("/users", tags=["social"])
async def search_users(
    request: Request,
    q: str = "",
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    viewer_id = await _optional_user_id(db, authorization)
    address = request.client.host if request.client else "unknown"
    identity = f"user:{viewer_id}" if viewer_id > 0 else f"ip:{address}"
    await enforce_rate_limit(db, f"user-search:{identity}", limit=120, window_seconds=60)
    normalized = q.strip()[:80]
    if len(normalized) < 2:
        return []
    needle = f"%{normalized.casefold()}%"
    searchable = not_(
        exists(
            select(UserPrivacySettings.user_id).where(
                UserPrivacySettings.user_id == User.id,
                UserPrivacySettings.searchable.is_(False),
            )
        )
    )
    where = and_(func.lower(User.username).like(needle), searchable)
    if viewer_id > 0:
        where = and_(where, User.id != viewer_id, _blocked_clause(viewer_id, User.id))
    rows = (
        await db.execute(
            select(User.id, User.username, User.avatar_url, User.xp, User.created_at)
            .where(where)
            .order_by(User.username.asc())
            .limit(30)
        )
    ).all()
    return [
        {
            "id": int(row.id),
            "username": row.username,
            "avatar_url": row.avatar_url,
            "xp": int(row.xp),
            "created_at": row.created_at.isoformat() if row.created_at else None,
        }
        for row in rows
    ]


@router.post("/users/profile", tags=["social"])
async def update_profile(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    username = str(payload.get("username", "")).strip()
    bio = str(payload.get("bio", "")).strip()
    avatar_url = str(payload.get("avatar_url", "")).strip()
    bio_font = str(payload.get("bio_font", "default")).strip()[:32] or "default"
    bio_color = payload.get("bio_color", 12307199)
    if not _USERNAME_RE.fullmatch(username):
        raise _error(422, "Geçerli kullanıcı adı gerekli.", "INVALID_USERNAME")
    if len(bio) > 500 or len(avatar_url) > 2048:
        raise _error(422, "Profil bilgileri çok uzun.", "INVALID_PROFILE")

    avatar_path = urlsplit(avatar_url).path
    avatar_match = re.fullmatch(
        r"/api/media/([a-f0-9]{32}\\.(?:jpg|png|webp))",
        avatar_path,
    )
    if avatar_match is not None:
        avatar_filename = avatar_match.group(1)
        approved_avatar = await db.scalar(
            select(MediaAsset.id)
            .where(
                MediaAsset.owner_id == user.id,
                MediaAsset.stored_name == avatar_filename,
                MediaAsset.status == "approved",
                MediaAsset.mime_type.in_(("image/jpeg", "image/png", "image/webp")),
            )
            .limit(1)
        )
        if approved_avatar is None:
            raise _error(
                422,
                "Profil fotoğrafı hesabına ait onaylı bir medya dosyası olmalı.",
                "AVATAR_NOT_APPROVED",
            )
        avatar_url = f"/api/media/{avatar_filename}"
    if not isinstance(bio_color, int) or bio_color < 0 or bio_color > 0xFFFFFFFF:
        raise _error(422, "Profil renk değeri geçersiz.", "INVALID_PROFILE_COLOR")
    enforce_text_moderation(username, "profile username")
    enforce_text_moderation(bio, "profile bio")

    existing = await db.scalar(
        select(User.id).where(User.username == username, User.id != user.id).limit(1)
    )
    if existing is not None:
        raise _error(409, "Kullanıcı adı kullanılıyor.", "USERNAME_TAKEN")
    user.username = username
    user.bio = bio
    user.avatar_url = avatar_url
    user.bio_font = bio_font
    user.bio_color = bio_color
    user.updated_at = datetime.now(UTC)
    try:
        await db.commit()
        await db.refresh(user)
    except IntegrityError:
        await db.rollback()
        raise _error(409, "Kullanıcı adı kullanılıyor.", "USERNAME_TAKEN") from None
    result = _user_public(user)
    result.update({"email": user.email, "coins": user.coins})
    return {"ok": True, "user": result}


async def _validate_relationship_target(db: AsyncSession, viewer_id: int, target_id: int) -> None:
    target = await db.get(User, target_id)
    if target is None:
        raise _error(404, "Geçerli kullanıcı bulunamadı.", "USER_NOT_FOUND")
    if viewer_id > 0 and bool(await db.scalar(
        select(exists().where(
            or_(
                and_(UserBlock.blocker_id == viewer_id, UserBlock.blocked_id == target_id),
                and_(UserBlock.blocker_id == target_id, UserBlock.blocked_id == viewer_id),
            )
        ))
    )):
        raise _error(404, "Bu kullanıcıya erişilemiyor.", "USER_NOT_FOUND")


@router.get("/users/followers", tags=["social"])
async def list_followers(
    user_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    viewer_id = await _optional_user_id(db, authorization)
    await _validate_relationship_target(db, viewer_id, user_id)
    where = and_(Follow.following_id == user_id, _blocked_clause(viewer_id, User.id))
    rows = (
        await db.execute(
            select(User.id, User.username, User.bio, User.avatar_url)
            .join(Follow, Follow.follower_id == User.id)
            .where(where)
            .order_by(Follow.created_at.desc())
        )
    ).all()
    return [{"id": int(r.id), "username": r.username, "bio": r.bio, "avatar_url": r.avatar_url} for r in rows]


@router.get("/users/following", tags=["social"])
async def list_following(
    user_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    viewer_id = await _optional_user_id(db, authorization)
    await _validate_relationship_target(db, viewer_id, user_id)
    where = and_(Follow.follower_id == user_id, _blocked_clause(viewer_id, User.id))
    rows = (
        await db.execute(
            select(User.id, User.username, User.bio, User.avatar_url)
            .join(Follow, Follow.following_id == User.id)
            .where(where)
            .order_by(Follow.created_at.desc())
        )
    ).all()
    return [{"id": int(r.id), "username": r.username, "bio": r.bio, "avatar_url": r.avatar_url} for r in rows]


@router.get("/users/{target_id:int}", tags=["social"])
async def get_user(
    target_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    viewer_id = await _optional_user_id(db, authorization)
    user = await db.get(User, target_id)
    if user is None:
        raise _error(404, "Kullanıcı bulunamadı.", "USER_NOT_FOUND")
    is_blocked = bool(await db.scalar(select(exists().where(
        or_(
            and_(UserBlock.blocker_id == viewer_id, UserBlock.blocked_id == target_id),
            and_(UserBlock.blocker_id == target_id, UserBlock.blocked_id == viewer_id),
        )
    )))) if viewer_id > 0 else False
    if is_blocked:
        raise _error(404, "Kullanıcı bulunamadı.", "USER_NOT_FOUND")
    followers, following = await _relationship_counts(db, target_id)
    follows = False
    if viewer_id > 0:
        follows = bool(await db.scalar(select(exists().where(
            Follow.follower_id == viewer_id,
            Follow.following_id == target_id,
        ))))
    result = _user_public(user)
    result.update({"followers": followers, "following": following, "following_me": follows})
    if viewer_id == target_id:
        result["email"] = user.email
    return result


@router.post("/follow", tags=["social"])
async def toggle_follow(
    request: Request,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    try:
        target_id = int(payload.get("following_id", 0))
    except (TypeError, ValueError):
        target_id = 0
    if target_id <= 0 or target_id == user.id:
        raise _error(422, "Geçerli bir kullanıcı seçmelisin.", "INVALID_FOLLOW_TARGET")
    target = await db.get(User, target_id)
    if target is None:
        raise _error(404, "Kullanıcı bulunamadı.", "USER_NOT_FOUND")
    if bool(await db.scalar(select(exists().where(
        or_(
            and_(UserBlock.blocker_id == user.id, UserBlock.blocked_id == target_id),
            and_(UserBlock.blocker_id == target_id, UserBlock.blocked_id == user.id),
        )
    )))):
        raise _error(403, "Engellenen kullanıcılar birbirini takip edemez.", "USER_BLOCKED")
    await enforce_rate_limit(db, f"follow-user:{user.id}", limit=150, window_seconds=3600)
    existing = await db.get(Follow, {"follower_id": user.id, "following_id": target_id})
    if existing is not None:
        await db.delete(existing)
        active = False
    else:
        db.add(Follow(follower_id=user.id, following_id=target_id))
        active = True
        await _notify(
            db, recipient_id=target_id, actor_id=user.id,
            event_type="follow", message=f"{user.username} seni takip etti.",
            target_type="user", target_id=user.id,
        )
    await db.commit()
    return {"ok": True, "active": active}


@router.get("/memories/{memory_id:int}/comments", tags=["social"])
async def list_comments(
    memory_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    viewer_id = await _optional_user_id(db, authorization)
    memory_visible = await db.scalar(select(exists().where(Memory.id == memory_id, _visible_clause(viewer_id))))
    if not memory_visible:
        raise _error(404, "Anı bulunamadı veya görüntüleme yetkin yok.", "MEMORY_NOT_FOUND")
    likes = select(func.count()).select_from(CommentLike).where(CommentLike.comment_id == Comment.id).scalar_subquery()
    liked = exists().where(CommentLike.comment_id == Comment.id, CommentLike.user_id == viewer_id)
    rows = (
        await db.execute(
            select(Comment, User.username.label("username"), User.avatar_url.label("avatar_url"),
                   likes.label("likes_count"), liked.label("liked"))
            .join(User, User.id == Comment.user_id, isouter=True)
            .where(Comment.memory_id == memory_id, _blocked_clause(viewer_id, Comment.user_id))
            .order_by(Comment.id.asc())
        )
    ).all()
    return [
        {
            "id": row[0].id, "memory_id": row[0].memory_id, "user_id": row[0].user_id,
            "parent_comment_id": row[0].parent_comment_id, "body": row[0].body,
            "updated_at": row[0].updated_at.isoformat() if row[0].updated_at else None,
            "username": row.username, "avatar_url": row.avatar_url,
            "likes_count": int(row.likes_count or 0), "liked": bool(row.liked),
        }
        for row in rows
    ]


@router.post("/comments", tags=["social"])
async def create_comment(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    try:
        memory_id = int(payload.get("memory_id", 0))
        parent_id = int(payload.get("parent_comment_id") or 0) or None
    except (TypeError, ValueError):
        raise _error(422, "Yorum bilgileri geçersiz.", "INVALID_COMMENT") from None
    body = str(payload.get("body", "")).strip()
    if memory_id <= 0 or not body or len(body.encode("utf-8")) > 5000:
        raise _error(422, "Geçerli bir anı ve 1-5000 karakterlik yorum gerekli.", "INVALID_COMMENT")
    enforce_text_moderation(body, "comment")
    memory = await db.scalar(select(Memory).where(Memory.id == memory_id, _visible_clause(user.id)).limit(1))
    if memory is None:
        raise _error(404, "Anı bulunamadı veya yorum yapma yetkin yok.", "MEMORY_NOT_FOUND")
    notification_target = memory.user_id
    if parent_id is not None:
        parent = await db.scalar(select(Comment).where(
            Comment.id == parent_id, Comment.memory_id == memory_id,
            Comment.parent_comment_id.is_(None),
        ).limit(1))
        if parent is None:
            raise _error(404, "Yanıtlanacak ana yorum bulunamadı.", "COMMENT_NOT_FOUND")
        blocked = bool(await db.scalar(select(exists().where(or_(
            and_(UserBlock.blocker_id == user.id, UserBlock.blocked_id == parent.user_id),
            and_(UserBlock.blocker_id == parent.user_id, UserBlock.blocked_id == user.id),
        )))))
        if blocked:
            raise _error(403, "Engelleme nedeniyle bu yoruma yanıt veremezsin.", "COMMENT_REPLY_FORBIDDEN")
        notification_target = parent.user_id

    comment = Comment(
        memory_id=memory_id, user_id=user.id, parent_comment_id=parent_id,
        body=body, updated_at=datetime.now(UTC),
    )
    db.add(comment)
    await db.flush()
    await _notify(
        db, recipient_id=notification_target, actor_id=user.id,
        event_type="comment", message=f"{user.username} anına yorum yaptı.",
        target_type="memory", target_id=memory_id, target_comment_id=comment.id,
    )
    await db.commit()
    return {"ok": True, "id": comment.id, "parent_comment_id": parent_id}


@router.post("/comments/{comment_id:int}/like", tags=["social"])
async def toggle_comment_like(
    comment_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    row = (await db.execute(
        select(Comment, Memory).join(Memory, Memory.id == Comment.memory_id)
        .where(Comment.id == comment_id).limit(1)
    )).first()
    if row is None:
        raise _error(404, "Yorum bulunamadı.", "COMMENT_NOT_FOUND")
    comment, memory = row
    if not await db.scalar(select(exists().where(Memory.id == memory.id, _visible_clause(user.id)))):
        raise _error(404, "Yorum bulunamadı veya beğeni yetkin yok.", "COMMENT_NOT_FOUND")
    if bool(await db.scalar(select(exists().where(or_(
        and_(UserBlock.blocker_id == user.id, UserBlock.blocked_id == comment.user_id),
        and_(UserBlock.blocker_id == comment.user_id, UserBlock.blocked_id == user.id),
    ))))):
        raise _error(404, "Yorum bulunamadı veya beğeni yetkin yok.", "COMMENT_NOT_FOUND")
    existing = await db.get(CommentLike, {"comment_id": comment_id, "user_id": user.id})
    if existing is not None:
        await db.delete(existing)
        active = False
    else:
        db.add(CommentLike(comment_id=comment_id, user_id=user.id))
        active = True
        await _notify(
            db, recipient_id=comment.user_id, actor_id=user.id,
            event_type="comment_like", message=f"{user.username} yorumunu beğendi.",
            target_type="memory", target_id=memory.id, target_comment_id=comment_id,
        )
    await db.commit()
    count = int(await db.scalar(select(func.count()).select_from(CommentLike).where(CommentLike.comment_id == comment_id)) or 0)
    return {"ok": True, "active": active, "count": count}


@router.post("/comments/{comment_id:int}/edit", tags=["social"])
async def edit_comment(
    comment_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    comment = await db.get(Comment, comment_id)
    if comment is None:
        raise _error(404, "Yorum bulunamadı.", "COMMENT_NOT_FOUND")
    if comment.user_id != user.id:
        raise _error(403, "Bu yorumu düzenleme yetkin yok.", "COMMENT_FORBIDDEN")
    body = str(payload.get("body", "")).strip()
    if not body or len(body.encode("utf-8")) > 5000:
        raise _error(422, "Yorum 1-5000 karakter arasında olmalı.", "INVALID_COMMENT")
    enforce_text_moderation(body, "comment")
    comment.body = body
    comment.updated_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True}


@router.delete("/comments/{comment_id:int}", tags=["social"])
async def delete_comment(
    comment_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    comment = await db.get(Comment, comment_id)
    if comment is None or comment.user_id != user.id:
        raise _error(404, "Yorum bulunamadı veya silme yetkin yok.", "COMMENT_NOT_FOUND")
    child_ids = list(
        await db.scalars(
            select(Comment.id).where(Comment.parent_comment_id == comment_id)
        )
    )
    delete_ids = [comment_id, *child_ids]
    await db.execute(delete(CommentLike).where(CommentLike.comment_id.in_(delete_ids)))
    if child_ids:
        await db.execute(delete(Comment).where(Comment.id.in_(child_ids)))
    await db.execute(delete(Comment).where(Comment.id == comment_id, Comment.user_id == user.id))
    await db.commit()
    return {"ok": True}


@router.post("/users/{target_id:int}/block", tags=["trust"])
async def block_user(
    target_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    if target_id <= 0 or target_id == user.id:
        raise _error(422, "Kendini engelleyemezsin.", "INVALID_BLOCK_TARGET")
    if await db.get(User, target_id) is None:
        raise _error(404, "Kullanıcı bulunamadı.", "USER_NOT_FOUND")
    if await db.get(UserBlock, {"blocker_id": user.id, "blocked_id": target_id}) is None:
        db.add(UserBlock(blocker_id=user.id, blocked_id=target_id))
    await db.execute(delete(Follow).where(or_(
        and_(Follow.follower_id == user.id, Follow.following_id == target_id),
        and_(Follow.follower_id == target_id, Follow.following_id == user.id),
    )))
    await db.commit()
    return {"ok": True, "blocked": True}


@router.delete("/users/{target_id:int}/block", tags=["trust"])
async def unblock_user(
    target_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    await db.execute(delete(UserBlock).where(
        UserBlock.blocker_id == user.id, UserBlock.blocked_id == target_id,
    ))
    await db.commit()
    return {"ok": True, "blocked": False}


@router.get("/blocks", tags=["trust"])
async def list_blocks(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    user = await _require_user(db, authorization)
    rows = (await db.execute(
        select(User.id, User.username, User.avatar_url, UserBlock.created_at)
        .join(UserBlock, UserBlock.blocked_id == User.id)
        .where(UserBlock.blocker_id == user.id)
        .order_by(UserBlock.created_at.desc())
    )).all()
    return [{"id": r.id, "username": r.username, "avatar_url": r.avatar_url,
             "created_at": r.created_at.isoformat() if r.created_at else None} for r in rows]


@router.get("/privacy/settings", tags=["trust"])
async def get_privacy_settings(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    settings = await db.get(UserPrivacySettings, user.id)
    return {"searchable": settings.searchable if settings else True}


@router.post("/privacy/settings", tags=["trust"])
async def update_privacy_settings(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    raw = payload.get("searchable")
    if not isinstance(raw, bool) and raw not in (0, 1, "0", "1"):
        raise _error(422, "Arama görünürlüğü tercihi geçersiz.", "INVALID_PRIVACY_SETTING")
    searchable = raw is True or raw == 1 or raw == "1"
    settings = await db.get(UserPrivacySettings, user.id)
    if settings is None:
        db.add(UserPrivacySettings(user_id=user.id, searchable=searchable, updated_at=datetime.now(UTC)))
    else:
        settings.searchable = searchable
        settings.updated_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True, "searchable": searchable}


@router.post("/reports", tags=["trust"])
async def create_report(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    target_type = str(payload.get("target_type", "")).strip()
    try:
        target_id = int(payload.get("target_id", 0))
    except (TypeError, ValueError):
        target_id = 0
    reason = str(payload.get("reason", "")).strip()
    details = str(payload.get("details", "")).strip()
    if target_type not in _ALLOWED_REPORT_TYPES or target_id <= 0 or reason not in _ALLOWED_REPORT_REASONS or len(details) > 2000:
        raise _error(422, "Şikâyet bilgileri geçersiz.", "INVALID_REPORT")

    if target_type == "user":
        target = await db.get(User, target_id)
        owner_id = target.id if target else None
    elif target_type == "memory":
        target = await db.get(Memory, target_id)
        owner_id = target.user_id if target else None
    elif target_type == "comment":
        target = await db.get(Comment, target_id)
        owner_id = target.user_id if target else None
    elif target_type == "live":
        target = await db.get(LiveRoom, target_id)
        owner_id = target.user_id if target else None
    elif target_type == "world_event":
        target = await db.get(WorldEvent, target_id)
        owner_id = target.organizer_id if target else None
    elif target_type == "world_event_chat_message":
        target = await db.get(WorldEventChatMessage, target_id)
        owner_id = target.user_id if target else None
    else:
        owner_id = None

    if owner_id is None:
        raise _error(404, "Şikâyet edilen içerik bulunamadı.", "REPORT_TARGET_NOT_FOUND")
    if owner_id == user.id:
        messages = {
            "user": "Kendi hesabını şikâyet edemezsin.",
            "memory": "Kendi anını şikâyet edemezsin.",
            "comment": "Kendi yorumunu şikâyet edemezsin.",
            "live": "Kendi yayınını şikâyet edemezsin.",
            "world_event": "Kendi etkinliğini şikâyet edemezsin.",
            "world_event_chat_message": "Kendi mesajını şikâyet edemezsin.",
        }
        raise _error(422, messages.get(target_type, "Kendi içeriğini şikâyet edemezsin."), "REPORT_OWN_CONTENT")
    report = ContentReport(
        reporter_id=user.id, target_type=target_type, target_id=target_id,
        reason=reason, details=details,
    )
    db.add(report)
    await db.commit()
    return {"ok": True, "report_id": report.id}
