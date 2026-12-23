import hashlib
import re
from typing import Any

from fastapi import APIRouter, Body, Depends, Header, HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings
from app.database import get_db
from app.models.connect import LiveRoom
from app.models.economy import CoinLedger, CreatorEarningsLedger, LiveGiftCatalog
from app.models.identity import User
from app.models.progression import UserBadge, XpLedger
from app.services.rate_limits import enforce_rate_limit
from app.api.routes.memories import _require_user

router = APIRouter()
_IDEMPOTENCY_RE = re.compile(r"^[A-Za-z0-9._:-]{8,128}$")


def _error(code: int, message: str, key: str) -> HTTPException:
    return HTTPException(status_code=code, detail={"message": message, "code": key})


def _admins() -> set[int]:
    ids = set()
    for raw in get_settings().admin_user_ids.split(","):
        if raw.strip().isdigit() and int(raw) > 0:
            ids.add(int(raw))
    return ids


async def _admin(authorization: str | None, db: AsyncSession) -> User:
    user = await _require_user(db, authorization)
    if user.id not in _admins():
        raise _error(403, "Yönetici yetkisi gerekli.", "ADMIN_FORBIDDEN")
    return user


@router.get("/coins/wallet", tags=["economy"])
async def coin_wallet(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    return {"ok": True, "coins": int(user.coins)}


@router.get("/coins/transactions", tags=["economy"])
async def coin_transactions(
    limit: int = 50,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    if not 1 <= limit <= 100:
        raise _error(422, "İşlem sayfası geçersiz.", "INVALID_LEDGER_LIMIT")
    rows = (await db.scalars(
        select(CoinLedger)
        .where(CoinLedger.user_id == user.id)
        .order_by(CoinLedger.id.desc())
        .limit(limit)
    )).all()
    return {
        "items": [
            {
                "id": row.id,
                "delta": row.delta,
                "balance_after": row.balance_after,
                "transaction_type": row.transaction_type,
                "reference_type": row.reference_type,
                "reference_id": row.reference_id,
                "created_at": row.created_at.isoformat() if row.created_at else None,
            }
            for row in rows
        ]
    }


@router.get("/live/gifts/catalog", tags=["economy"])
async def live_gift_catalog(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    await _require_user(db, authorization)
    rows = (await db.scalars(
        select(LiveGiftCatalog)
        .where(LiveGiftCatalog.enabled.is_(True))
        .order_by(LiveGiftCatalog.coin_cost.asc())
    )).all()
    return [{"gift_key": row.gift_key, "title": row.title, "coin_cost": row.coin_cost} for row in rows]


@router.post("/admin/live/gifts", tags=["economy"])
async def upsert_live_gift(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    await _admin(authorization, db)
    key = str(payload.get("gift_key", "")).strip().lower()
    title = str(payload.get("title", "")).strip()
    try:
        cost = int(payload.get("coin_cost", 0))
    except (TypeError, ValueError):
        cost = 0
    enabled = payload.get("enabled", True)
    if not re.fullmatch(r"[a-z0-9_-]{2,48}", key) or not title or len(title) > 80 or cost <= 0 or not isinstance(enabled, bool):
        raise _error(422, "Hediye bilgileri geçersiz.", "INVALID_GIFT")
    row = await db.get(LiveGiftCatalog, key)
    if row is None:
        row = LiveGiftCatalog(gift_key=key, title=title, coin_cost=cost, enabled=enabled)
        db.add(row)
    else:
        row.title, row.coin_cost, row.enabled = title, cost, enabled
    await db.commit()
    return {"ok": True, "gift_key": key, "coin_cost": cost}


@router.post("/live/{live_id:int}/gift", tags=["economy"])
async def send_live_gift(
    live_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"live-gift-user:{user.id}", limit=120, window_seconds=3600)
    share = get_settings().coin_creator_share_basis_points
    if share is None or not 0 <= share <= 10000:
        raise _error(503, "Hediye gelir paylaşımı yapılandırılmamış.", "ECONOMY_NOT_CONFIGURED")
    gift_key = str(payload.get("gift_key", "")).strip().lower()
    idempotency_key = str(payload.get("idempotency_key", "")).strip()
    if not _IDEMPOTENCY_RE.fullmatch(idempotency_key):
        raise _error(422, "Tekil işlem anahtarı gerekli.", "IDEMPOTENCY_KEY_REQUIRED")
    prior = await db.scalar(
        select(CoinLedger).where(
            CoinLedger.user_id == user.id,
            CoinLedger.idempotency_key == idempotency_key,
        ).limit(1)
    )
    if prior is not None:
        return {"ok": True, "deduplicated": True, "balance": prior.balance_after}
    gift = await db.get(LiveGiftCatalog, gift_key)
    room = await db.scalar(
        select(LiveRoom).where(LiveRoom.id == live_id, LiveRoom.status == "live").limit(1)
    )
    if gift is None or not gift.enabled:
        raise _error(404, "Hediye bulunamadı.", "GIFT_NOT_FOUND")
    if room is None or room.user_id == user.id:
        raise _error(404, "Canlı yayın bulunamadı.", "LIVE_NOT_FOUND")
    creator = await db.scalar(select(User).where(User.id == room.user_id).with_for_update())
    sender = await db.scalar(select(User).where(User.id == user.id).with_for_update())
    if creator is None or sender is None:
        raise _error(404, "Kullanıcı bulunamadı.", "USER_NOT_FOUND")
    # Recheck after obtaining the sender row lock. Concurrent retries may both
    # pass the first lookup; the second transaction must observe the first write.
    prior = await db.scalar(
        select(CoinLedger).where(
            CoinLedger.user_id == user.id,
            CoinLedger.idempotency_key == idempotency_key,
        ).limit(1)
    )
    if prior is not None:
        await db.rollback()
        return {"ok": True, "deduplicated": True, "balance": prior.balance_after}
    if sender.coins < gift.coin_cost:
        raise _error(409, "Yetersiz jeton bakiyesi.", "INSUFFICIENT_COINS")

    sender.coins -= gift.coin_cost
    creator_amount = gift.coin_cost * share // 10000
    platform_amount = gift.coin_cost - creator_amount
    db.add(CoinLedger(
        user_id=user.id,
        delta=-gift.coin_cost,
        balance_after=sender.coins,
        transaction_type="live_gift",
        reference_type="live",
        reference_id=str(live_id),
        idempotency_key=idempotency_key,
    ))
    db.add(CreatorEarningsLedger(
        creator_user_id=creator.id,
        sender_user_id=user.id,
        live_id=live_id,
        coin_amount=gift.coin_cost,
        creator_amount=creator_amount,
        platform_amount=platform_amount,
        idempotency_key=hashlib.sha256(f"{user.id}:{idempotency_key}".encode()).hexdigest(),
    ))
    await db.commit()
    return {
        "ok": True,
        "deduplicated": False,
        "balance": sender.coins,
        "creator_amount": creator_amount,
        "platform_amount": platform_amount,
    }


@router.get("/creator/earnings", tags=["economy"])
async def creator_earnings(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    rows = (await db.scalars(
        select(CreatorEarningsLedger)
        .where(CreatorEarningsLedger.creator_user_id == user.id)
        .order_by(CreatorEarningsLedger.id.desc())
        .limit(100)
    )).all()
    return {
        "total_creator_coins": sum(row.creator_amount for row in rows),
        "items": [
            {
                "id": row.id,
                "coin_amount": row.coin_amount,
                "creator_amount": row.creator_amount,
                "platform_amount": row.platform_amount,
                "live_id": row.live_id,
                "created_at": row.created_at.isoformat() if row.created_at else None,
            }
            for row in rows
        ],
    }


@router.post("/products/purchase/verify", tags=["economy"])
async def verify_store_purchase(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> None:
    await _require_user(db, authorization)
    raise _error(
        503,
        "Apple/Google makbuz doğrulaması yapılandırılmadan jeton satın alma etkinleştirilemez.",
        "PURCHASE_VERIFICATION_NOT_CONFIGURED",
    )


@router.get("/progression", tags=["progression"])
async def progression_summary(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    rows = (await db.scalars(
        select(UserBadge).where(UserBadge.user_id == user.id).order_by(UserBadge.awarded_at.desc())
    )).all()
    xp_rows = (await db.scalars(
        select(XpLedger).where(XpLedger.user_id == user.id).order_by(XpLedger.id.desc()).limit(100)
    )).all()
    return {
        "xp": int(user.xp),
                "coins": int(user.coins),
        "badges": [{"key": row.badge_key, "awarded_at": row.awarded_at.isoformat()} for row in rows],
        "recent_xp": [
            {"amount": row.amount, "reason": row.reason, "created_at": row.created_at.isoformat()}
            for row in xp_rows
        ],
    }


@router.get("/progression/badges", tags=["progression"])
async def progression_badges(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    user = await _require_user(db, authorization)
    rows = (await db.scalars(
        select(UserBadge).where(UserBadge.user_id == user.id).order_by(UserBadge.awarded_at.desc())
    )).all()
    return [{"key": row.badge_key, "awarded_at": row.awarded_at.isoformat()} for row in rows]
