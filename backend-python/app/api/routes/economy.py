import json
import re
from datetime import UTC, datetime, timedelta
from typing import Any

from fastapi import APIRouter, Body, Depends, Header, HTTPException, Query
from sqlalchemy import and_, case, func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import get_settings, require_live_broadcasting_enabled
from app.database import get_db
from app.models.connect import LiveGift, LivePeer, LiveRoom, Notification
from app.models.economy import CoinPurchase, CoinTransaction, CreatorEarningsLedger
from app.models.identity import User
from app.models.social import UserBlock
from app.models.progression import UserBadge, XpLedger
from app.services.rate_limits import enforce_rate_limit
from app.api.routes.memories import _require_user

router = APIRouter()
_IDEMPOTENCY_RE = re.compile(r"^[A-Za-z0-9._:-]{12,128}$")
_LIVE_GIFT_CATALOG: tuple[dict[str, Any], ...] = (
    {"key": "rose", "name": "Gül", "emoji": "🌹", "coin_price": 10, "category": "popular", "effect": "small"},
    {"key": "heart", "name": "Kalp", "emoji": "💗", "coin_price": 15, "category": "popular", "effect": "small"},
    {"key": "star", "name": "Yıldız", "emoji": "⭐", "coin_price": 25, "category": "popular", "effect": "small"},
    {"key": "coffee", "name": "Kahve", "emoji": "☕", "coin_price": 50, "category": "basic", "effect": "medium"},
    {"key": "crown", "name": "Taç", "emoji": "👑", "coin_price": 100, "category": "premium", "effect": "medium"},
    {"key": "diamond", "name": "Elmas", "emoji": "💎", "coin_price": 100, "category": "premium", "effect": "large"},
    {"key": "rocket", "name": "Roket", "emoji": "🚀", "coin_price": 500, "category": "special", "effect": "large"},
    {"key": "fireworks", "name": "Havai Fişek", "emoji": "🎆", "coin_price": 1000, "category": "special", "effect": "fullscreen"},
    {"key": "galaxy", "name": "Galaksi", "emoji": "🌌", "coin_price": 5000, "category": "legendary", "effect": "fullscreen"},
)
_GIFT_BY_KEY = {gift["key"]: gift for gift in _LIVE_GIFT_CATALOG}



def _as_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def _error(status_code: int, message: str, code: str) -> HTTPException:
    return HTTPException(status_code=status_code, detail={"message": message, "code": code})


def _idempotency_key(value: Any) -> str | None:
    if value is None or value == "":
        return None
    if not isinstance(value, str):
        raise _error(422, "İşlem anahtarı geçersiz.", "INVALID_IDEMPOTENCY_KEY")
    key = value.strip()
    if not _IDEMPOTENCY_RE.fullmatch(key):
        raise _error(422, "İşlem anahtarı 12-128 güvenli karakterden oluşmalı.", "INVALID_IDEMPOTENCY_KEY")
    return key


async def _blocked_pair(db: AsyncSession, first_id: int, second_id: int) -> bool:
    return bool(await db.scalar(
        select(UserBlock.blocker_id).where(or_(
            and_(UserBlock.blocker_id == first_id, UserBlock.blocked_id == second_id),
            and_(UserBlock.blocker_id == second_id, UserBlock.blocked_id == first_id),
        )).limit(1)
    ))


def _coin_packages() -> list[dict[str, Any]]:
    raw = (get_settings().coin_products_json or "").strip()
    if not raw:
        return []
    try:
        decoded = json.loads(raw)
    except (TypeError, ValueError):
        return []
    if not isinstance(decoded, list):
        return []
    packages: list[dict[str, Any]] = []
    seen: set[str] = set()
    for row in decoded:
        if not isinstance(row, dict):
            continue
        product_id = str(row.get("product_id", "")).strip()
        try:
            coins = int(row.get("coins"))
        except (TypeError, ValueError):
            continue
        if (
            not re.fullmatch(r"[A-Za-z0-9._-]{3,100}", product_id)
            or not 1 <= coins <= 1_000_000
            or product_id in seen
        ):
            continue
        seen.add(product_id)
        packages.append({"product_id": product_id, "coins": coins})
    return packages


@router.post("/coins/gift", tags=["economy"])
async def send_coin_gift(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    sender = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"coin-gift-user:{sender.id}", limit=60, window_seconds=3600)
    try:
        recipient_id = int(payload.get("to_user", 0))
        amount = int(payload.get("amount", 0))
    except (TypeError, ValueError):
        raise _error(422, "Geçerli hediye bilgisi gerekli.", "INVALID_GIFT") from None
    key = _idempotency_key(payload.get("idempotency_key"))
    if recipient_id <= 0 or recipient_id == sender.id or amount <= 0 or amount > 100000:
        raise _error(422, "Geçerli hediye bilgisi gerekli.", "INVALID_GIFT")

    try:
        if key is not None:
            prior = await db.scalar(select(CoinTransaction).where(
                CoinTransaction.from_user == sender.id,
                CoinTransaction.idempotency_key == key,
            ).limit(1))
            if prior is not None:
                if prior.type != "gift" or prior.to_user != recipient_id or prior.amount != amount:
                    raise _error(409, "İşlem anahtarı farklı bir coin işlemi için kullanılmış.", "IDEMPOTENCY_CONFLICT")
                await db.rollback()
                return {"ok": True}

        recipient = await db.scalar(
            select(User).where(User.id == recipient_id).with_for_update().limit(1)
        )
        sender_locked = await db.scalar(
            select(User).where(User.id == sender.id).with_for_update().limit(1)
        )
        if recipient is None:
            raise _error(404, "Hediye gönderilecek kullanıcı bulunamadı.", "USER_NOT_FOUND")
        if sender_locked is None:
            raise _error(401, "Oturum gerekli.", "AUTH_REQUIRED")

        if key is not None:
            prior = await db.scalar(select(CoinTransaction).where(
                CoinTransaction.from_user == sender.id,
                CoinTransaction.idempotency_key == key,
            ).limit(1))
            if prior is not None:
                if prior.type != "gift" or prior.to_user != recipient_id or prior.amount != amount:
                    raise _error(409, "İşlem anahtarı farklı bir coin işlemi için kullanılmış.", "IDEMPOTENCY_CONFLICT")
                await db.rollback()
                return {"ok": True}

        if sender_locked.coins < amount:
            raise _error(422, "Yetersiz coin.", "INSUFFICIENT_COINS")
        sender_locked.coins -= amount
        recipient.coins += amount
        db.add(CoinTransaction(
            from_user=sender.id,
            to_user=recipient_id,
            amount=amount,
            type="gift",
            idempotency_key=key,
        ))
        await db.commit()
    except IntegrityError:
        await db.rollback()
        if key is not None:
            prior = await db.scalar(select(CoinTransaction).where(
                CoinTransaction.from_user == sender.id,
                CoinTransaction.idempotency_key == key,
            ).limit(1))
            if prior is not None and prior.type == "gift" and prior.to_user == recipient_id and prior.amount == amount:
                return {"ok": True}
        raise _error(409, "Coin işlemi tekrarı veya çakışması algılandı.", "IDEMPOTENCY_CONFLICT") from None
    return {"ok": True}


@router.get("/coins/products", tags=["economy"])
async def coin_products(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    await _require_user(db, authorization)
    return {
        "packages": _coin_packages(),
        "purchases_enabled": False,
        "message": "Mağaza satın alma doğrulaması tamamlanana kadar jeton yükleme kapalıdır.",
    }


@router.get("/coins/wallet", tags=["economy"])
async def coin_wallet(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    transactions = (await db.scalars(
        select(CoinTransaction).where(or_(
            CoinTransaction.from_user == user.id,
            CoinTransaction.to_user == user.id,
        )).order_by(CoinTransaction.id.desc()).limit(30)
    )).all()
    purchases = (await db.scalars(
        select(CoinPurchase).where(CoinPurchase.user_id == user.id)
        .order_by(CoinPurchase.id.desc()).limit(20)
    )).all()
    return {
        "available_coins": int(user.coins),
        "transactions": [
            {
                "id": row.id,
                "type": row.type,
                "amount": row.amount,
                "created_at": row.created_at.isoformat() if row.created_at else None,
                "direction": "outgoing" if row.from_user == user.id else "incoming",
                "counterparty_user_id": row.to_user if row.from_user == user.id else row.from_user,
            }
            for row in transactions
        ],
        "purchases": [
            {
                "id": row.id,
                "product_id": row.product_id,
                "coin_amount": row.coin_amount,
                "quantity": row.quantity,
                "status": row.status,
                "environment": row.environment,
                "created_at": row.created_at.isoformat() if row.created_at else None,
                "verified_at": row.verified_at.isoformat() if row.verified_at else None,
            }
            for row in purchases
        ],
    }


@router.get("/coins/transactions", tags=["economy"])
async def coin_transactions(
    limit: int = Query(default=50, ge=1, le=100),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    rows = (await db.scalars(
        select(CoinTransaction).where(or_(
            CoinTransaction.from_user == user.id,
            CoinTransaction.to_user == user.id,
        )).order_by(CoinTransaction.id.desc()).limit(limit)
    )).all()
    return {
        "items": [
            {
                "id": row.id,
                "type": row.type,
                "amount": row.amount,
                "created_at": row.created_at.isoformat() if row.created_at else None,
                "direction": "outgoing" if row.from_user == user.id else "incoming",
                "counterparty_user_id": row.to_user if row.from_user == user.id else row.from_user,
            }
            for row in rows
        ]
    }


@router.get("/live/gifts/catalog", tags=["economy"], dependencies=[Depends(require_live_broadcasting_enabled)])
async def live_gift_catalog(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"live-gift-catalog-user:{user.id}", limit=300, window_seconds=3600)
    return {"gifts": list(_LIVE_GIFT_CATALOG)}


@router.post("/live/{live_id:int}/gift", tags=["economy"], dependencies=[Depends(require_live_broadcasting_enabled)])
async def send_live_gift(
    live_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    sender = await _require_user(db, authorization)
    sender_id = sender.id
    await enforce_rate_limit(db, f"live-gift-user:{sender_id}", limit=90, window_seconds=3600)
    gift_key = str(payload.get("gift_key", "")).strip()
    gift = _GIFT_BY_KEY.get(gift_key)
    quantity_raw = payload.get("quantity", 1)
    if isinstance(quantity_raw, bool) or not isinstance(quantity_raw, (int, str)) or (isinstance(quantity_raw, str) and not quantity_raw.isdigit()):
        raise _error(422, "Hediye adedi geçersiz.", "INVALID_GIFT_QUANTITY")
    quantity = int(quantity_raw)
    key = _idempotency_key(payload.get("idempotency_key"))
    if live_id <= 0 or gift is None or not 1 <= quantity <= 99:
        raise _error(422, "Geçerli canlı hediyesi ve adet bilgisi gerekli.", "INVALID_GIFT")
    amount = int(gift["coin_price"]) * quantity
    if amount <= 0 or amount > 100000:
        raise _error(422, "Hediye toplam jeton sınırını aşıyor.", "INVALID_GIFT_AMOUNT")

    try:
        if key is not None:
            prior = await db.scalar(select(CoinTransaction).where(
                CoinTransaction.from_user == sender_id,
                CoinTransaction.idempotency_key == key,
            ).limit(1))
            if prior is not None:
                prior_gift = await db.scalar(select(LiveGift).where(
                    LiveGift.sender_id == sender_id,
                    LiveGift.idempotency_key == key,
                ).limit(1))
                earning = await db.scalar(select(CreatorEarningsLedger).where(
                    CreatorEarningsLedger.live_gift_id == (prior_gift.id if prior_gift else -1)
                ).limit(1))
                if (
                    prior.type != "live_gift" or prior.amount != amount
                    or prior.to_user is None or prior_gift is None or earning is None
                    or prior_gift.live_id != live_id
                    or prior_gift.receiver_id != prior.to_user
                    or prior_gift.gift_key != gift_key
                    or prior_gift.amount != amount
                    or prior_gift.quantity != quantity
                    or earning.gross_coin_amount != amount
                ):
                    raise _error(409, "İşlem anahtarı farklı bir canlı hediyesi için kullanılmış.", "IDEMPOTENCY_CONFLICT")
                await db.rollback()
                current_balance = int(await db.scalar(select(User.coins).where(User.id == sender_id)) or 0)
                return {
                    "gift": gift["name"], "gift_key": gift_key, "quantity": quantity,
                    "unit_amount": gift["coin_price"], "amount": amount,
                    "sender_balance": current_balance, "deduplicated": True,
                }

        room = await db.scalar(select(LiveRoom).where(
            LiveRoom.id == live_id, LiveRoom.status == "live"
        ).limit(1))
        if room is None:
            raise _error(404, "Canlı yayın sona ermiş.", "LIVE_NOT_FOUND")
        if room.user_id == sender_id:
            raise _error(422, "Kendi yayınına hediye gönderemezsin.", "LIVE_GIFT_SELF")
        if await _blocked_pair(db, sender_id, room.user_id):
            raise _error(403, "Engelleme nedeniyle hediye gönderilemez.", "USER_BLOCKED")
        now = datetime.now(UTC)
        peer = await db.scalar(select(LivePeer.peer_id).where(
            LivePeer.live_id == live_id,
            LivePeer.user_id == sender_id,
            LivePeer.last_seen_at >= now - timedelta(seconds=90),
        ).limit(1))
        if peer is None:
            raise _error(403, "Hediye göndermek için canlı yayına katılmış olmalısın.", "LIVE_MEMBERSHIP_REQUIRED")

        creator = await db.scalar(select(User).where(User.id == room.user_id).with_for_update().limit(1))
        sender_locked = await db.scalar(select(User).where(User.id == sender_id).with_for_update().limit(1))
        if creator is None or sender_locked is None:
            raise _error(404, "Kullanıcı bulunamadı.", "USER_NOT_FOUND")

        if key is not None:
            prior = await db.scalar(select(CoinTransaction).where(
                CoinTransaction.from_user == sender_id,
                CoinTransaction.idempotency_key == key,
            ).limit(1))
            if prior is not None:
                if prior.type != "live_gift" or prior.amount != amount or prior.to_user != creator.id:
                    raise _error(409, "İşlem anahtarı farklı bir işlem için kullanılmış.", "IDEMPOTENCY_CONFLICT")
                await db.rollback()
                current_balance = int(await db.scalar(select(User.coins).where(User.id == sender_id)) or 0)
                return {
                    "gift": gift["name"], "gift_key": gift_key, "quantity": quantity,
                    "unit_amount": gift["coin_price"], "amount": amount,
                    "sender_balance": current_balance, "deduplicated": True,
                }

        if sender_locked.coins < amount:
            raise _error(422, "Yetersiz coin bakiyesi.", "INSUFFICIENT_COINS")
        sender_locked.coins -= amount
        transaction = CoinTransaction(
            from_user=sender_id,
            to_user=creator.id,
            amount=amount,
            type="live_gift",
            idempotency_key=key,
        )
        gift_row = LiveGift(
            live_id=live_id,
            sender_id=sender_id,
            receiver_id=creator.id,
            gift_key=gift_key,
            amount=amount,
            quantity=quantity,
            idempotency_key=key,
        )
        db.add_all([transaction, gift_row])
        await db.flush()
        db.add(CreatorEarningsLedger(
            live_gift_id=gift_row.id,
            creator_user_id=creator.id,
            sender_user_id=sender_id,
            live_id=live_id,
            gift_key=gift_key,
            quantity=quantity,
            gross_coin_amount=amount,
            status="pending",
        ))
        db.add(Notification(
            user_id=creator.id,
            type="live_gift",
            text=f"@{sender.username} canlı yayınında {gift['name']}" + (f" x{quantity}" if quantity > 1 else "") + " gönderdi.",
            target_type="live",
            target_id=live_id,
            actor_user_id=sender_id,
        ))
        await db.commit()
        return {
            "gift": gift["name"],
            "gift_key": gift_key,
            "quantity": quantity,
            "unit_amount": gift["coin_price"],
            "amount": amount,
            "sender_balance": sender_locked.coins,
        }
    except IntegrityError:
        await db.rollback()
        if key is not None:
            prior = await db.scalar(select(CoinTransaction).where(
                CoinTransaction.from_user == sender_id,
                CoinTransaction.idempotency_key == key,
            ).limit(1))
            if prior is not None and prior.type == "live_gift" and prior.amount == amount and prior.to_user is not None:
                return {"gift": gift["name"], "gift_key": gift_key, "quantity": quantity,
                        "unit_amount": gift["coin_price"], "amount": amount,
                        "sender_balance": int(await db.scalar(select(User.coins).where(User.id == sender_id)) or 0),
                        "deduplicated": True}
        raise _error(409, "Canlı hediye işlemi tekrarı veya çakışması algılandı.", "IDEMPOTENCY_CONFLICT") from None


@router.get("/creator/earnings", tags=["economy"], dependencies=[Depends(require_live_broadcasting_enabled)])
async def creator_earnings(
    limit: int = Query(default=30, ge=1, le=100),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    summary = (await db.execute(
        select(
            func.count(CreatorEarningsLedger.id),
            func.coalesce(func.sum(CreatorEarningsLedger.gross_coin_amount), 0),
            func.coalesce(func.sum(
                case((CreatorEarningsLedger.status == "pending", CreatorEarningsLedger.gross_coin_amount), else_=0)
            ), 0),
            func.coalesce(func.sum(
                case((CreatorEarningsLedger.status == "settled", CreatorEarningsLedger.gross_coin_amount), else_=0)
            ), 0),
            func.coalesce(func.sum(
                case((CreatorEarningsLedger.status == "legacy", CreatorEarningsLedger.gross_coin_amount), else_=0)
            ), 0),
        ).where(CreatorEarningsLedger.creator_user_id == user.id)
    )).one()
    rows = (await db.execute(
        select(
            CreatorEarningsLedger,
            User.username.label("sender_username"),
        )
        .outerjoin(User, User.id == CreatorEarningsLedger.sender_user_id)
        .where(CreatorEarningsLedger.creator_user_id == user.id)
        .order_by(CreatorEarningsLedger.id.desc())
        .limit(limit)
    )).all()
    return {
        "gift_count": int(summary[0] or 0),
        "total_gift_coins": int(summary[1] or 0),
        "pending_gift_coins": int(summary[2] or 0),
        "settled_gift_coins": int(summary[3] or 0),
        "legacy_gift_coins": int(summary[4] or 0),
        "withdrawable_amount": 0,
        "cash_payout_enabled": False,
        "unit": "gift_coin",
        "items": [{
            "id": row[0].id,
            "live_gift_id": row[0].live_gift_id,
            "live_id": row[0].live_id,
            "gift_key": row[0].gift_key,
            "quantity": row[0].quantity,
            "gross_coin_amount": row[0].gross_coin_amount,
            "status": row[0].status,
            "created_at": _as_utc(row[0].created_at).isoformat() if row[0].created_at else None,
            "sender_username": row.sender_username,
        } for row in rows],
    }


@router.post("/coins/purchases/verify", tags=["economy"])
@router.post("/products/purchase/verify", tags=["economy"])
async def verify_store_purchase(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> None:
    await _require_user(db, authorization)
    raise _error(
        503,
        "Mağaza satın alma doğrulaması henüz yapılandırılmadı. Jeton bakiyeniz değiştirilmedi.",
        "IAP_VERIFICATION_NOT_CONFIGURED",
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
