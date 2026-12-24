from datetime import UTC, datetime, timedelta
import hashlib
import html
from pathlib import Path
import re
import secrets
from typing import Any

import httpx
from fastapi import APIRouter, Body, Depends, Header, HTTPException, Request
from sqlalchemy import and_, delete, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.routes.identity import _resolve_user
from app.config import get_settings
from app.database import get_db
from app.models.account_deletion import AccountDeletionCode
from app.models.clans import Clan, ClanEvent, ClanEventAttendee, ClanMember, ClanMessage, ClanMission, ClanMissionContribution
from app.models.collections import MemoryCollection, MemoryCollectionItem
from app.models.connect import (
    AdminAnnouncement,
    LiveChatMessage,
    LivePeer,
    LiveGift,
    LiveRoom,
    LiveSignal,
    MediaAsset,
    Message,
    Notification,
    NotificationDevice,
)
from app.models.economy import CoinLedger, CoinPurchase, CoinTransaction, CreatorEarningsLedger
from app.models.identity import Session, User
from app.models.memory import Memory, MemoryLike, MemorySave
from app.models.progression import UserBadge, XpLedger
from app.models.recovery import PasswordRecoveryCode
from app.models.regions import RegionalMessage
from app.models.social import (
    Comment,
    CommentLike,
    ContentReport,
    Follow,
    UserBlock,
    UserPrivacySettings,
)
from app.models.world import (
    MapAdCampaign,
    WorldEvent,
    WorldEventAttendee,
    WorldEventChatMessage,
    WorldEventReminder,
)
from app.services.passwords import hash_password, verify_password
from app.services.rate_limits import enforce_rate_limit

router = APIRouter()
_EMAIL_RE = re.compile(r"^[^\s@]+@[^\s@]+\.[^\s@]+$")
_CODE_RE = re.compile(r"^\d{8}$")
_STORED_NAME_RE = re.compile(r"^[a-f0-9]{32}\.[a-z0-9]{2,8}$")


def _error(status_code: int, message: str, code: str) -> HTTPException:
    return HTTPException(
        status_code=status_code,
        detail={"message": message, "code": code},
    )


def _ip_hash(request: Request) -> str:
    address = request.client.host if request.client else "unknown"
    return hashlib.sha256(address.encode("utf-8")).hexdigest()


async def _send_account_deletion_email(email: str, code: str, username: str) -> None:
    settings = get_settings()
    api_key = (settings.resend_api_key or "").strip()
    sender = (settings.mail_from or "").strip()
    if not api_key or not sender:
        raise _error(
            503,
            "BEN e-posta gönderim hizmeti sunucuda henüz yapılandırılmadı.",
            "ACCOUNT_DELETION_UNAVAILABLE",
        )

    safe_name = html.escape(username, quote=True)
    safe_code = html.escape(code, quote=True)
    payload = {
        "from": sender,
        "to": [email],
        "subject": "BEN hesabı silme talebini doğrula",
        "text": (
            f"Merhaba {username},\\n\\nBEN hesabını ve ilişkili verilerini silmek için "
            f"bu tek kullanımlık kodu kullan: {code}\\n\\n"
            "Kod 15 dakika geçerlidir. Bu talebi sen başlatmadıysan e-postayı yok sayabilirsin; hesabın silinmez."
        ),
        "html": (
            '<div style="font-family:Arial,sans-serif;color:#111827;line-height:1.6">'
            "<h2>BEN hesap silme talebi</h2>"
            f"<p>Merhaba {safe_name},</p>"
            "<p>Hesabını ve ilişkili verilerini silmek için bu tek kullanımlık kodu kullan:</p>"
            f'<p style="font-size:30px;font-weight:700;letter-spacing:8px">{safe_code}</p>'
            "<p>Kod 15 dakika geçerlidir. Bu talebi sen başlatmadıysan e-postayı yok sayabilirsin; hesabın silinmez.</p>"
            "</div>"
        ),
    }
    try:
        async with httpx.AsyncClient(timeout=12.0) as client:
            response = await client.post(
                "https://api.resend.com/emails",
                headers={
                    "Authorization": f"Bearer {api_key}",
                    "User-Agent": "BENApp-API/1.0",
                },
                json=payload,
            )
            response.raise_for_status()
    except httpx.HTTPError:
        raise _error(
            503,
            "Şu anda doğrulama e-postası gönderilemedi. Daha sonra tekrar dene.",
            "ACCOUNT_DELETION_UNAVAILABLE",
        ) from None


def _local_media_paths(user_avatar_url: str, stored_names: list[str]) -> list[Path]:
    root = Path(get_settings().media_storage_root).expanduser().resolve()
    quarantine = root / ".quarantine"
    candidates = set(stored_names)
    avatar_name = Path(user_avatar_url.split("?", 1)[0]).name
    if _STORED_NAME_RE.fullmatch(avatar_name):
        candidates.add(avatar_name)

    allowed_roots = [root]
    if quarantine.is_dir() and not quarantine.is_symlink():
        allowed_roots.append(quarantine.resolve())

    paths: list[Path] = []
    for name in candidates:
        if not _STORED_NAME_RE.fullmatch(name):
            continue
        for allowed_root in allowed_roots:
            candidate = allowed_root / name
            if candidate.is_symlink():
                continue
            path = candidate.resolve()
            try:
                path.relative_to(allowed_root)
            except ValueError:
                continue
            if path.parent == allowed_root:
                paths.append(path)
    return paths


async def _delete_account_data(db: AsyncSession, user: User) -> None:
    user_id = user.id
    memory_ids = select(Memory.id).where(Memory.user_id == user_id)
    comment_ids = select(Comment.id).where(
        or_(Comment.user_id == user_id, Comment.memory_id.in_(memory_ids))
    )
    live_ids = select(LiveRoom.id).where(LiveRoom.user_id == user_id)
    event_ids = select(WorldEvent.id).where(WorldEvent.organizer_id == user_id)
    peer_ids = select(LivePeer.peer_id).where(
        or_(LivePeer.user_id == user_id, LivePeer.live_id.in_(live_ids))
    )
    event_chat_ids = select(WorldEventChatMessage.id).where(
        or_(
            WorldEventChatMessage.user_id == user_id,
            WorldEventChatMessage.event_id.in_(event_ids),
        )
    )

    stored_names = list(await db.scalars(
        select(MediaAsset.stored_name).where(MediaAsset.owner_id == user_id)
    ))
    files_to_remove = _local_media_paths(user.avatar_url or "", stored_names)

    # Remove polymorphic references before deleting the underlying records.
    await db.execute(delete(ContentReport).where(or_(
        ContentReport.reporter_id == user_id,
        and_(ContentReport.target_type == "user", ContentReport.target_id == user_id),
        and_(ContentReport.target_type == "memory", ContentReport.target_id.in_(memory_ids)),
        and_(ContentReport.target_type == "comment", ContentReport.target_id.in_(comment_ids)),
        and_(ContentReport.target_type == "live", ContentReport.target_id.in_(live_ids)),
        and_(ContentReport.target_type == "world_event", ContentReport.target_id.in_(event_ids)),
        and_(
            ContentReport.target_type == "world_event_chat_message",
            ContentReport.target_id.in_(event_chat_ids),
        ),
    )))
    await db.execute(
        update(ContentReport)
        .where(ContentReport.reviewed_by == user_id)
        .values(reviewed_by=None)
    )
    await db.execute(delete(Notification).where(or_(
        Notification.user_id == user_id,
        Notification.actor_user_id == user_id,
        and_(Notification.target_type == "user", Notification.target_id == user_id),
        and_(Notification.target_type == "memory", Notification.target_id.in_(memory_ids)),
        and_(Notification.target_type == "comment", Notification.target_id.in_(comment_ids)),
        Notification.target_comment_id.in_(comment_ids),
        and_(Notification.target_type == "live", Notification.target_id.in_(live_ids)),
        and_(Notification.target_type == "world_event", Notification.target_id.in_(event_ids)),
        and_(
            Notification.target_type == "world_event_chat_message",
            Notification.target_id.in_(event_chat_ids),
        ),
    )))

    await db.execute(delete(LiveGift).where(or_(
        LiveGift.sender_id == user_id,
        LiveGift.receiver_id == user_id,
        LiveGift.live_id.in_(live_ids),
    )))
    await db.execute(delete(CreatorEarningsLedger).where(or_(
        CreatorEarningsLedger.creator_user_id == user_id,
        CreatorEarningsLedger.sender_user_id == user_id,
        CreatorEarningsLedger.live_id.in_(live_ids),
    )))
    await db.execute(delete(LiveSignal).where(or_(
        LiveSignal.live_id.in_(live_ids),
        LiveSignal.from_peer.in_(peer_ids),
        LiveSignal.to_peer.in_(peer_ids),
    )))
    await db.execute(delete(LiveChatMessage).where(or_(
        LiveChatMessage.user_id == user_id,
        LiveChatMessage.live_id.in_(live_ids),
    )))
    await db.execute(delete(LivePeer).where(or_(
        LivePeer.user_id == user_id,
        LivePeer.live_id.in_(live_ids),
    )))

    await db.execute(delete(AdminAnnouncement).where(or_(
        AdminAnnouncement.admin_user_id == user_id,
        AdminAnnouncement.target_user_id == user_id,
    )))
    await db.execute(delete(NotificationDevice).where(NotificationDevice.user_id == user_id))
    await db.execute(delete(UserPrivacySettings).where(UserPrivacySettings.user_id == user_id))
    await db.execute(delete(PasswordRecoveryCode).where(PasswordRecoveryCode.user_id == user_id))
    await db.execute(delete(AccountDeletionCode).where(AccountDeletionCode.user_id == user_id))

    await db.execute(delete(CommentLike).where(or_(
        CommentLike.user_id == user_id,
        CommentLike.comment_id.in_(comment_ids),
    )))
    await db.execute(delete(Comment).where(or_(
        Comment.user_id == user_id,
        Comment.memory_id.in_(memory_ids),
    )))
    await db.execute(delete(MemoryLike).where(or_(
        MemoryLike.user_id == user_id,
        MemoryLike.memory_id.in_(memory_ids),
    )))
    await db.execute(delete(MemorySave).where(or_(
        MemorySave.user_id == user_id,
        MemorySave.memory_id.in_(memory_ids),
    )))
    collection_ids = select(MemoryCollection.id).where(MemoryCollection.user_id == user_id)
    await db.execute(delete(MemoryCollectionItem).where(
        MemoryCollectionItem.collection_id.in_(collection_ids)
    ))
    await db.execute(delete(MemoryCollection).where(MemoryCollection.user_id == user_id))
    await db.execute(delete(Memory).where(Memory.user_id == user_id))

    await db.execute(delete(Message).where(or_(
        Message.sender_id == user_id,
        Message.receiver_id == user_id,
    )))
    await db.execute(delete(Follow).where(or_(
        Follow.follower_id == user_id,
        Follow.following_id == user_id,
    )))
    await db.execute(delete(UserBlock).where(or_(
        UserBlock.blocker_id == user_id,
        UserBlock.blocked_id == user_id,
    )))
    # Clan rows are removed in dependency order so the erasure workflow
    # remains correct even when a database connection does not enforce FK
    # cascades. Records in clans owned by this user are removed for all members.
    owned_clan_ids = select(Clan.id).where(Clan.owner_id == user_id)
    removed_clan_event_ids = select(ClanEvent.id).where(or_(
        ClanEvent.created_by == user_id,
        ClanEvent.clan_id.in_(owned_clan_ids),
    ))
    removed_clan_mission_ids = select(ClanMission.id).where(or_(
        ClanMission.created_by == user_id,
        ClanMission.clan_id.in_(owned_clan_ids),
    ))
    await db.execute(delete(ClanEventAttendee).where(or_(
        ClanEventAttendee.user_id == user_id,
        ClanEventAttendee.clan_id.in_(owned_clan_ids),
        ClanEventAttendee.event_id.in_(removed_clan_event_ids),
    )))
    await db.execute(delete(ClanEvent).where(or_(
        ClanEvent.created_by == user_id,
        ClanEvent.clan_id.in_(owned_clan_ids),
    )))
    await db.execute(delete(ClanMissionContribution).where(or_(
        ClanMissionContribution.user_id == user_id,
        ClanMissionContribution.clan_id.in_(owned_clan_ids),
        ClanMissionContribution.mission_id.in_(removed_clan_mission_ids),
    )))
    await db.execute(delete(ClanMission).where(or_(
        ClanMission.created_by == user_id,
        ClanMission.clan_id.in_(owned_clan_ids),
    )))
    await db.execute(delete(ClanMessage).where(or_(
        ClanMessage.user_id == user_id,
        ClanMessage.clan_id.in_(owned_clan_ids),
    )))
    await db.execute(delete(ClanMember).where(or_(
        ClanMember.user_id == user_id,
        ClanMember.clan_id.in_(owned_clan_ids),
    )))
    await db.execute(delete(Clan).where(Clan.owner_id == user_id))

    await db.execute(delete(RegionalMessage).where(RegionalMessage.user_id == user_id))

    await db.execute(delete(WorldEventReminder).where(or_(
        WorldEventReminder.user_id == user_id,
        WorldEventReminder.event_id.in_(event_ids),
    )))
    await db.execute(delete(WorldEventChatMessage).where(or_(
        WorldEventChatMessage.user_id == user_id,
        WorldEventChatMessage.event_id.in_(event_ids),
    )))
    await db.execute(delete(WorldEventAttendee).where(or_(
        WorldEventAttendee.user_id == user_id,
        WorldEventAttendee.event_id.in_(event_ids),
    )))
    await db.execute(delete(WorldEvent).where(WorldEvent.organizer_id == user_id))
    # A map advertisement belongs to the business account, not its creator's
    # identity. Preserve it but remove the deleted account reference.
    await db.execute(
        update(MapAdCampaign)
        .where(MapAdCampaign.created_by == user_id)
        .values(created_by=None)
    )

    await db.execute(delete(CoinPurchase).where(CoinPurchase.user_id == user_id))
    await db.execute(delete(CoinTransaction).where(or_(
        CoinTransaction.from_user == user_id,
        CoinTransaction.to_user == user_id,
    )))
    await db.execute(delete(CoinLedger).where(CoinLedger.user_id == user_id))
    await db.execute(delete(XpLedger).where(XpLedger.user_id == user_id))
    await db.execute(delete(UserBadge).where(UserBadge.user_id == user_id))
    await db.execute(delete(MediaAsset).where(MediaAsset.owner_id == user_id))
    await db.execute(delete(Session).where(Session.user_id == user_id))
    await db.delete(user)
    await db.commit()

    # Files are removed only after the database transaction commits. All
    # candidates are constrained to the configured private media directory.
    for path in files_to_remove:
        try:
            path.unlink(missing_ok=True)
        except OSError:
            # Database erasure must not be rolled back because an offline
            # storage volume temporarily prevents physical file cleanup.
            continue


@router.post("/account/delete", tags=["identity"])
async def delete_own_account(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user, _ = await _resolve_user(db, authorization)
    password = str(payload.get("password", ""))
    if not verify_password(password, user.password_hash):
        raise _error(403, "Şifren doğru değil.", "PASSWORD_CONFIRMATION_FAILED")
    await enforce_rate_limit(
        db,
        f"account-delete-user:{user.id}",
        limit=5,
        window_seconds=3600,
    )
    await _delete_account_data(db, user)
    return {"ok": True, "deleted": True}


@router.post("/account/deletion/request", tags=["identity"])
async def request_account_deletion(
    request: Request,
    payload: dict[str, Any] = Body(...),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    email = str(payload.get("email", "")).strip().lower()
    if not _EMAIL_RE.fullmatch(email):
        raise _error(422, "Geçerli bir e-posta adresi gir.", "INVALID_EMAIL")

    settings = get_settings()
    if not (settings.resend_api_key or "").strip() or not (settings.mail_from or "").strip():
        raise _error(
            503,
            "BEN e-posta gönderim hizmeti sunucuda henüz yapılandırılmadı.",
            "ACCOUNT_DELETION_UNAVAILABLE",
        )

    ip_identity = _ip_hash(request)
    await enforce_rate_limit(
        db,
        f"account-deletion-request-ip:{ip_identity}",
        limit=5,
        window_seconds=3600,
    )
    await enforce_rate_limit(
        db,
        f"account-deletion-request-email:{hashlib.sha256(email.encode()).hexdigest()}",
        limit=3,
        window_seconds=3600,
    )
    user = await db.scalar(select(User).where(User.email == email).limit(1))
    if user is None:
        return {"ok": True, "accepted": True}

    code = f"{secrets.randbelow(100_000_000):08d}"
    code_hash = hash_password(code)
    deletion_code = await db.get(AccountDeletionCode, user.id)
    now = datetime.now(UTC)
    if deletion_code is None:
        deletion_code = AccountDeletionCode(
            user_id=user.id,
            code_hash=code_hash,
            attempts=0,
            expires_at=now + timedelta(minutes=15),
        )
        db.add(deletion_code)
    else:
        deletion_code.code_hash = code_hash
        deletion_code.attempts = 0
        deletion_code.expires_at = now + timedelta(minutes=15)
        deletion_code.created_at = now
    await db.commit()

    try:
        await _send_account_deletion_email(email, code, user.username)
    except HTTPException:
        await db.execute(delete(AccountDeletionCode).where(
            AccountDeletionCode.user_id == user.id,
            AccountDeletionCode.code_hash == code_hash,
        ))
        await db.commit()
        raise
    return {"ok": True, "accepted": True}


@router.post("/account/deletion/confirm", tags=["identity"])
async def confirm_account_deletion(
    request: Request,
    payload: dict[str, Any] = Body(...),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    email = str(payload.get("email", "")).strip().lower()
    code = str(payload.get("code", "")).strip()
    if not _EMAIL_RE.fullmatch(email) or not _CODE_RE.fullmatch(code):
        raise _error(422, "Kod hatalı veya süresi dolmuş.", "INVALID_ACCOUNT_DELETION_CODE")

    ip_identity = _ip_hash(request) if request is not None else "unknown"
    await enforce_rate_limit(
        db,
        f"account-deletion-confirm-ip:{ip_identity}",
        limit=12,
        window_seconds=3600,
    )
    await enforce_rate_limit(
        db,
        f"account-deletion-confirm-email:{hashlib.sha256(email.encode()).hexdigest()}",
        limit=8,
        window_seconds=900,
    )
    user = await db.scalar(select(User).where(User.email == email).limit(1))
    if user is None:
        raise _error(422, "Kod hatalı veya süresi dolmuş.", "INVALID_ACCOUNT_DELETION_CODE")

    deletion_code = await db.scalar(
        select(AccountDeletionCode)
        .where(AccountDeletionCode.user_id == user.id)
        .with_for_update()
        .limit(1)
    )
    expires_at = deletion_code.expires_at if deletion_code is not None else None
    if expires_at is not None and expires_at.tzinfo is None:
        expires_at = expires_at.replace(tzinfo=UTC)
    if (
        deletion_code is None
        or deletion_code.attempts >= 5
        or expires_at is None
        or expires_at <= datetime.now(UTC)
    ):
        raise _error(422, "Kod hatalı veya süresi dolmuş.", "INVALID_ACCOUNT_DELETION_CODE")

    if not verify_password(code, deletion_code.code_hash):
        deletion_code.attempts += 1
        await db.commit()
        raise _error(422, "Kod hatalı veya süresi dolmuş.", "INVALID_ACCOUNT_DELETION_CODE")

    # The code row is deleted within the same transaction as account erasure,
    # so concurrent confirmation requests cannot reuse it after a commit.
    await _delete_account_data(db, user)
    return {"ok": True, "deleted": True}
