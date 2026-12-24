from datetime import UTC, datetime, timedelta
import base64
import hashlib
import hmac
import json
import re
from typing import Any

from fastapi import APIRouter, Body, Depends, Header, HTTPException, Request
from sqlalchemy import and_, delete, exists, func, not_, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.routes.memories import _optional_user_id, _require_user
from app.config import get_settings, require_live_broadcasting_enabled
from app.database import get_db
from app.models.connect import LiveChatMessage, LivePeer, LiveRoom, LiveSignal
from app.models.identity import User
from app.models.social import UserBlock
from app.services.content_filter import enforce_text_moderation
from app.services.rate_limits import enforce_rate_limit

router = APIRouter(dependencies=[Depends(require_live_broadcasting_enabled)])
_PEER_ID_RE = re.compile(r"^[A-Za-z0-9._:-]{1,100}$")
_CONTROL_RE = re.compile(r"[\x00-\x08\x0B\x0C\x0E-\x1F]")


def _error(status_code: int, message: str, code: str) -> HTTPException:
    return HTTPException(status_code=status_code, detail={"message": message, "code": code})


def _blocked(user_a: int, user_b):
    return exists().where(
        or_(
            and_(UserBlock.blocker_id == user_a, UserBlock.blocked_id == user_b),
            and_(UserBlock.blocker_id == user_b, UserBlock.blocked_id == user_a),
        )
    )


def _peer_id(value: Any) -> str:
    peer_id = str(value or "").strip()
    if not _PEER_ID_RE.fullmatch(peer_id):
        raise _error(422, "Geçerli canlı bağlantı kimliği gerekli.", "INVALID_LIVE_PEER")
    return peer_id


async def _prune_stale(db: AsyncSession) -> None:
    now = datetime.now(UTC)
    host_cutoff = now - timedelta(seconds=75)
    peer_cutoff = now - timedelta(seconds=90)
    await db.execute(
        update(LiveRoom)
        .where(
            LiveRoom.status == "live",
            not_(
                exists().where(
                    LivePeer.live_id == LiveRoom.id,
                    LivePeer.role == "host",
                    LivePeer.last_seen_at > host_cutoff,
                )
            ),
        )
        .values(status="ended")
    )
    await db.execute(
        delete(LivePeer).where(
            or_(
                LivePeer.last_seen_at < peer_cutoff,
                exists().where(LiveRoom.id == LivePeer.live_id, LiveRoom.status != "live"),
            )
        )
    )
    await db.execute(
        delete(LiveSignal).where(
            or_(
                exists().where(LiveRoom.id == LiveSignal.live_id, LiveRoom.status != "live"),
                not_(exists().where(LivePeer.live_id == LiveSignal.live_id, LivePeer.peer_id == LiveSignal.from_peer)),
                not_(exists().where(LivePeer.live_id == LiveSignal.live_id, LivePeer.peer_id == LiveSignal.to_peer)),
            )
        )
    )
    await db.commit()


async def _require_peer(
    db: AsyncSession,
    live_id: int,
    peer_id: str,
    user_id: int,
) -> LivePeer:
    live = await db.get(LiveRoom, live_id)
    if live is None or live.status != "live":
        raise _error(404, "Canlı yayın sona ermiş.", "LIVE_NOT_FOUND")
    peer = await db.scalar(
        select(LivePeer).where(
            LivePeer.live_id == live_id,
            LivePeer.peer_id == peer_id,
            LivePeer.user_id == user_id,
        ).limit(1)
    )
    if peer is None:
        raise _error(403, "Canlı bağlantı kimliği doğrulanamadı.", "LIVE_PEER_FORBIDDEN")
    cutoff = datetime.now(UTC) - timedelta(seconds=90)
    last_seen_at = peer.last_seen_at
    if last_seen_at.tzinfo is None:
        last_seen_at = last_seen_at.replace(tzinfo=UTC)
    if last_seen_at < cutoff:
        raise _error(403, "Canlı bağlantı süresi dolmuş.", "LIVE_PEER_EXPIRED")
    if await db.scalar(select(_blocked(user_id, live.user_id))):
        raise _error(403, "Engelleme nedeniyle bu canlı yayına erişilemiyor.", "USER_BLOCKED")
    return peer


@router.get("/live/ice-servers", tags=["live"])
async def ice_servers(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    settings = get_settings()
    ice_servers: list[dict[str, Any]] = [
        {"urls": ["stun:stun.l.google.com:19302", "stun:stun.cloudflare.com:3478"]}
    ]
    raw_urls = (settings.turn_urls or "").strip()
    secret = (settings.turn_shared_secret or "").strip()
    turn_urls: list[str] = []
    if raw_urls and secret:
        for raw_url in raw_urls.split(","):
            url = raw_url.strip()
            if not url.lower().startswith(("turn:", "turns:")):
                continue
            if len(url) > 255 or any(ch.isspace() for ch in url):
                continue
            if url not in turn_urls:
                turn_urls.append(url)
    if turn_urls:
        expiry = int(datetime.now(UTC).timestamp()) + 3600
        username = f"{expiry}:{user.id}"
        credential = base64.b64encode(
            hmac.new(secret.encode("utf-8"), username.encode("utf-8"), hashlib.sha1).digest()
        ).decode("ascii")
        ice_servers.append({"urls": turn_urls, "username": username, "credential": credential})
    return {"ok": True, "ice_servers": ice_servers, "turn_available": len(ice_servers) > 1}


@router.get("/live", tags=["live"])
async def list_live_rooms(
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    viewer_id = await _optional_user_id(db, authorization)
    await _prune_stale(db)
    active_peers = (
        select(func.count())
        .select_from(LivePeer)
        .where(
            LivePeer.live_id == LiveRoom.id,
            LivePeer.role == "viewer",
            LivePeer.last_seen_at > datetime.now(UTC) - timedelta(seconds=30),
            not_(_blocked(viewer_id, LivePeer.user_id)) if viewer_id > 0 else True,
        )
        .scalar_subquery()
    )
    rows = (
        await db.execute(
            select(LiveRoom, User.username, User.avatar_url, active_peers.label("viewers"))
            .join(User, User.id == LiveRoom.user_id)
            .where(
                LiveRoom.status == "live",
                not_(_blocked(viewer_id, LiveRoom.user_id)) if viewer_id > 0 else True,
            )
            .order_by(LiveRoom.id.desc())
        )
    ).all()
    return [
        {
            "id": row[0].id,
            "user_id": row[0].user_id,
            "title": row[0].title,
            "place": row[0].place,
            "status": row[0].status,
            "host_peer_id": row[0].host_peer_id,
            "viewers": int(row.viewers or 0),
            "username": row.username,
            "avatar_url": row.avatar_url,
            "created_at": row[0].created_at.isoformat() if row[0].created_at else None,
        }
        for row in rows
    ]


@router.post("/live", tags=["live"])
async def create_live_room(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"live-start-user:{user.id}", limit=6, window_seconds=3600)
    host_peer_id = _peer_id(payload.get("host_peer_id"))
    title = str(payload.get("title", "BEN CANLI")).strip()
    place = str(payload.get("place", "")).strip()
    if not title or len(title) > 160 or len(place) > 200:
        raise _error(422, "Canlı yayın başlığı veya konumu geçersiz.", "INVALID_LIVE")
    enforce_text_moderation(title, "live title")
    enforce_text_moderation(place, "live place")

    existing = (
        await db.scalars(select(LiveRoom).where(LiveRoom.user_id == user.id, LiveRoom.status == "live"))
    ).all()
    for room in existing:
        room.status = "ended"
        await db.execute(delete(LivePeer).where(LivePeer.live_id == room.id))
        await db.execute(delete(LiveSignal).where(LiveSignal.live_id == room.id))

    room = LiveRoom(user_id=user.id, title=title, place=place, status="live", host_peer_id=host_peer_id)
    db.add(room)
    await db.flush()
    db.add(LivePeer(peer_id=host_peer_id, live_id=room.id, user_id=user.id, role="host"))
    await db.commit()
    return {"ok": True, "id": room.id, "user_id": user.id, "host_peer_id": host_peer_id}


@router.post("/live/{live_id:int}/join", tags=["live"])
async def join_live_room(
    live_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"live-join-user:{user.id}", limit=60, window_seconds=3600)
    await _prune_stale(db)
    peer_id = _peer_id(payload.get("peer_id"))
    room = await db.scalar(select(LiveRoom).where(LiveRoom.id == live_id, LiveRoom.status == "live").limit(1))
    if room is None:
        raise _error(404, "Canlı yayın bulunamadı.", "LIVE_NOT_FOUND")
    if room.user_id == user.id:
        raise _error(409, "Yayıncı zaten bu oturumda.", "LIVE_ALREADY_HOST")
    if await db.scalar(select(_blocked(user.id, room.user_id))):
        raise _error(403, "Engelleme nedeniyle bu canlı yayına katılamazsın.", "USER_BLOCKED")
    existing = await db.get(LivePeer, peer_id)
    if existing is not None and (
        existing.live_id != live_id or existing.user_id != user.id or existing.role != "viewer"
    ):
        raise _error(409, "Bu canlı bağlantı kimliği zaten kullanımda.", "LIVE_PEER_CONFLICT")
    if existing is None:
        db.add(LivePeer(peer_id=peer_id, live_id=live_id, user_id=user.id, role="viewer"))
    else:
        existing.last_seen_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True, "live_id": live_id, "host_peer_id": room.host_peer_id, "title": room.title}


@router.get("/live/{live_id:int}/peers", tags=["live"])
async def list_live_peers(
    live_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    room = await db.scalar(select(LiveRoom).where(LiveRoom.id == live_id, LiveRoom.status == "live").limit(1))
    if room is None or room.user_id != user.id:
        raise _error(403, "Canlı izleyici listesine erişim yok.", "LIVE_PEERS_FORBIDDEN")
    await _prune_stale(db)
    rows = (
        await db.execute(
            select(LivePeer.peer_id, LivePeer.user_id, LivePeer.joined_at)
            .where(
                LivePeer.live_id == live_id,
                LivePeer.role == "viewer",
                LivePeer.last_seen_at > datetime.now(UTC) - timedelta(seconds=30),
                not_(_blocked(user.id, LivePeer.user_id)),
            )
            .order_by(LivePeer.joined_at.asc())
        )
    ).all()
    return {
        "ok": True,
        "peers": [
            {"peer_id": row.peer_id, "user_id": row.user_id, "joined_at": row.joined_at.isoformat()}
            for row in rows
        ],
        "host_peer_id": room.host_peer_id,
    }


@router.get("/live/{live_id:int}/signals", tags=["live"])
async def get_live_signals(
    live_id: int,
    request: Request,
    peer_id: str,
    ack_mode: str = "",
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"live-poll-user:{user.id}", limit=6000, window_seconds=3600)
    peer_id = _peer_id(peer_id)
    await _require_peer(db, live_id, peer_id, user.id)
    rows = (
        await db.scalars(
            select(LiveSignal)
            .where(LiveSignal.live_id == live_id, LiveSignal.to_peer == peer_id)
            .order_by(LiveSignal.id.asc())
            .limit(100)
        )
    ).all()
    result = []
    for row in rows:
        try:
            payload = json.loads(row.payload)
        except (TypeError, ValueError):
            payload = {}
        result.append({
            "id": row.id,
            "from_peer": row.from_peer,
            "to_peer": row.to_peer,
            "kind": row.kind,
            "payload": payload,
            "created_at": row.created_at.isoformat() if row.created_at else None,
        })
    if ack_mode != "1" and rows:
        ids = [row.id for row in rows]
        await db.execute(delete(LiveSignal).where(
            LiveSignal.live_id == live_id,
            LiveSignal.to_peer == peer_id,
            LiveSignal.id.in_(ids),
        ))
        await db.commit()
    return {"ok": True, "signals": result}


@router.post("/live/{live_id:int}/signals/ack", tags=["live"])
async def acknowledge_live_signals(
    live_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, int]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"live-signal-ack-user:{user.id}", limit=6000, window_seconds=3600)
    peer_id = _peer_id(payload.get("peer_id"))
    raw_ids = payload.get("signal_ids")
    if not isinstance(raw_ids, list) or len(raw_ids) > 100:
        raise _error(422, "Sinyal kimlik listesi gerekli.", "INVALID_SIGNAL_ACK")
    ids: list[int] = []
    for value in raw_ids:
        if isinstance(value, bool) or not str(value).isdigit() or int(value) <= 0:
            raise _error(422, "Sinyal kimlikleri pozitif tam sayı olmalı.", "INVALID_SIGNAL_ACK")
        ids.append(int(value))
    ids = list(dict.fromkeys(ids))
    await _require_peer(db, live_id, peer_id, user.id)
    if not ids:
        return {"ok": True, "acked": 0}
    result = await db.execute(delete(LiveSignal).where(
        LiveSignal.live_id == live_id,
        LiveSignal.to_peer == peer_id,
        LiveSignal.id.in_(ids),
    ))
    await db.commit()
    return {"ok": True, "acked": int(result.rowcount or 0)}


@router.post("/live/{live_id:int}/signal", tags=["live"])
async def send_live_signal(
    live_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"live-signal-user:{user.id}", limit=3600, window_seconds=3600)
    from_peer = _peer_id(payload.get("from_peer"))
    to_peer = _peer_id(payload.get("to_peer"))
    kind = str(payload.get("kind", "")).strip()
    signal_payload = payload.get("payload")
    if kind not in {"offer", "answer", "candidate"} or not isinstance(signal_payload, (dict, list)):
        raise _error(422, "Geçerli canlı sinyali gerekli.", "INVALID_LIVE_SIGNAL")
    encoded = json.dumps(signal_payload, ensure_ascii=False, separators=(",", ":"))
    if len(encoded.encode("utf-8")) > 65536:
        raise _error(413, "Sinyal verisi çok büyük.", "LIVE_SIGNAL_TOO_LARGE")

    sender = await _require_peer(db, live_id, from_peer, user.id)
    target = await db.scalar(select(LivePeer).where(
        LivePeer.live_id == live_id,
        LivePeer.peer_id == to_peer,
    ).limit(1))
    if target is None:
        raise _error(404, "Alıcı peer bulunamadı.", "LIVE_PEER_NOT_FOUND")
    if await db.scalar(select(_blocked(user.id, target.user_id))):
        raise _error(403, "Engelleme nedeniyle canlı bağlantı kurulamaz.", "USER_BLOCKED")
    db.add(LiveSignal(
        live_id=live_id,
        from_peer=from_peer,
        to_peer=to_peer,
        kind=kind,
        payload=encoded,
    ))
    sender.last_seen_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True}


@router.post("/live/{live_id:int}/heartbeat", tags=["live"])
async def live_heartbeat(
    live_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    peer_id = _peer_id(payload.get("peer_id"))
    peer = await db.scalar(select(LivePeer).where(
        LivePeer.peer_id == peer_id,
        LivePeer.live_id == live_id,
        LivePeer.user_id == user.id,
    ).limit(1))
    room = await db.scalar(select(LiveRoom).where(LiveRoom.id == live_id, LiveRoom.status == "live").limit(1))
    if peer is None or room is None:
        return {"ok": False}
    peer.last_seen_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True}


@router.post("/live/{live_id:int}/leave", tags=["live"])
async def leave_live_room(
    live_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    peer_id = _peer_id(payload.get("peer_id"))
    peer = await db.scalar(select(LivePeer).where(
        LivePeer.peer_id == peer_id,
        LivePeer.live_id == live_id,
        LivePeer.user_id == user.id,
    ).limit(1))
    if peer is None:
        return {"ok": False}
    if peer.role == "host":
        room = await db.get(LiveRoom, live_id)
        if room is not None:
            room.status = "ended"
        await db.execute(delete(LivePeer).where(LivePeer.live_id == live_id))
        await db.execute(delete(LiveSignal).where(LiveSignal.live_id == live_id))
    else:
        await db.delete(peer)
        await db.execute(delete(LiveSignal).where(
            LiveSignal.live_id == live_id,
            or_(LiveSignal.from_peer == peer_id, LiveSignal.to_peer == peer_id),
        ))
    await db.commit()
    return {"ok": True}


@router.post("/live/{live_id:int}/stop", tags=["live"])
async def stop_live_room(
    live_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    room = await db.scalar(select(LiveRoom).where(
        LiveRoom.id == live_id,
        LiveRoom.user_id == user.id,
        LiveRoom.status == "live",
    ).limit(1))
    if room is None:
        return {"ok": False}
    room.status = "ended"
    await db.execute(delete(LivePeer).where(LivePeer.live_id == live_id))
    await db.execute(delete(LiveSignal).where(LiveSignal.live_id == live_id))
    await db.commit()
    return {"ok": True}


@router.get("/live/{live_id:int}/chat", tags=["live"])
async def get_live_chat(
    live_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"live-chat-read-user:{user.id}", limit=900, window_seconds=3600)
    room = await db.get(LiveRoom, live_id)
    if room is None or room.status != "live":
        raise _error(404, "Canlı yayın sona ermiş.", "LIVE_NOT_FOUND")
    if await db.scalar(select(_blocked(user.id, room.user_id))):
        raise _error(403, "Engelleme nedeniyle canlı sohbete erişilemiyor.", "USER_BLOCKED")
    active_peer = await db.scalar(select(exists().where(
        LivePeer.live_id == live_id,
        LivePeer.user_id == user.id,
        LivePeer.last_seen_at > datetime.now(UTC) - timedelta(seconds=90),
    )))
    if not active_peer:
        raise _error(403, "Sohbeti görmek için canlı yayına katılmalısın.", "LIVE_CHAT_FORBIDDEN")
    rows = (
        await db.execute(
            select(LiveChatMessage, User.username, User.avatar_url)
            .join(User, User.id == LiveChatMessage.user_id)
            .where(
                LiveChatMessage.live_id == live_id,
                not_(_blocked(user.id, LiveChatMessage.user_id)),
            )
            .order_by(LiveChatMessage.id.desc())
            .limit(40)
        )
    ).all()
    messages = [
        {
            "id": row[0].id,
            "body": row[0].body,
            "created_at": row[0].created_at.isoformat() if row[0].created_at else None,
            "user_id": row[0].user_id,
            "username": row.username,
            "avatar_url": row.avatar_url,
        }
        for row in reversed(rows)
    ]
    return {"messages": messages, "gifts": [], "host_user_id": room.user_id}


@router.post("/live/{live_id:int}/chat", tags=["live"])
async def send_live_chat(
    live_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"live-chat-user:{user.id}", limit=180, window_seconds=3600)
    room = await db.get(LiveRoom, live_id)
    if room is None or room.status != "live":
        raise _error(404, "Canlı yayın sona ermiş.", "LIVE_NOT_FOUND")
    body = str(payload.get("body", "")).strip()
    if not body or len(body) > 300 or _CONTROL_RE.search(body):
        raise _error(422, "Canlı yorumu 1-300 karakter olmalı.", "INVALID_LIVE_CHAT")
    enforce_text_moderation(body, "live chat")
    if await db.scalar(select(_blocked(user.id, room.user_id))):
        raise _error(403, "Engelleme nedeniyle canlı sohbete erişilemiyor.", "USER_BLOCKED")
    active_peer = await db.scalar(select(exists().where(
        LivePeer.live_id == live_id,
        LivePeer.user_id == user.id,
        LivePeer.last_seen_at > datetime.now(UTC) - timedelta(seconds=90),
    )))
    if not active_peer:
        raise _error(403, "Yorum yapmak için canlı yayına katılmalısın.", "LIVE_CHAT_FORBIDDEN")
    message = LiveChatMessage(live_id=live_id, user_id=user.id, body=body)
    db.add(message)
    await db.commit()
    await db.refresh(message)
    return {
        "ok": True,
        "message": {
            "id": message.id,
            "body": message.body,
            "created_at": message.created_at.isoformat() if message.created_at else None,
            "user_id": user.id,
            "username": user.username,
            "avatar_url": user.avatar_url,
        },
    }
