from datetime import UTC, datetime, timedelta
import math
from typing import Any

from fastapi import APIRouter, Body, Depends, Header, HTTPException, Query
from sqlalchemy import and_, case, delete, exists, func, or_, select, update
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.clans import (
    Clan,
    ClanEvent,
    ClanEventAttendee,
    ClanMember,
    ClanMessage,
    ClanMission,
    ClanMissionContribution,
)
from app.models.identity import User
from app.models.social import UserBlock
from app.services.content_filter import enforce_text_moderation
from app.services.rate_limits import enforce_rate_limit
from app.api.routes.memories import _require_user

router = APIRouter()
_JOIN_POLICIES = {"open", "approval"}
_EVENT_STATUSES = {"going", "interested", "cancel"}


def _error(status_code: int, message: str, code: str) -> HTTPException:
    return HTTPException(status_code=status_code, detail={"message": message, "code": code})


def _utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def _parse_datetime(value: Any, label: str) -> datetime:
    if not isinstance(value, str):
        raise _error(422, f"{label} tarihi gerekli.", "INVALID_CLAN_ACTIVITY_DATE")
    try:
        result = datetime.fromisoformat(value.strip().replace("Z", "+00:00"))
    except ValueError:
        raise _error(422, f"{label} tarihi geçersiz.", "INVALID_CLAN_ACTIVITY_DATE") from None
    if result.tzinfo is None:
        result = result.replace(tzinfo=UTC)
    return result.astimezone(UTC)


def _clean_text(value: Any, *, minimum: int, maximum: int, label: str) -> str:
    result = str(value or "").strip()
    if not minimum <= len(result) <= maximum:
        raise _error(422, f"{label} {minimum}-{maximum} karakter arasında olmalı.", "INVALID_CLAN_INPUT")
    return result


async def _membership(db: AsyncSession, clan_id: int, user_id: int) -> ClanMember | None:
    return await db.get(ClanMember, {"clan_id": clan_id, "user_id": user_id})


async def _active_membership(db: AsyncSession, clan_id: int, user_id: int) -> ClanMember:
    clan = await db.get(Clan, clan_id)
    membership = await _membership(db, clan_id, user_id)
    if clan is None or clan.status != "active":
        raise _error(404, "Klan bulunamadı.", "CLAN_NOT_FOUND")
    if membership is None or membership.status != "active":
        raise _error(403, "Bu klanın üyesi değilsin.", "CLAN_MEMBERSHIP_REQUIRED")
    return membership


async def _manager(db: AsyncSession, clan_id: int, user_id: int) -> ClanMember:
    membership = await _active_membership(db, clan_id, user_id)
    if membership.role not in {"owner", "admin"}:
        raise _error(403, "Bu işlem için klan yöneticisi olmalısın.", "CLAN_MANAGER_REQUIRED")
    return membership


async def _clan_json(db: AsyncSession, clan: Clan, viewer_id: int) -> dict[str, Any]:
    owner = await db.get(User, clan.owner_id)
    membership = await _membership(db, clan.id, viewer_id)
    member_count = int(await db.scalar(
        select(func.count()).select_from(ClanMember).where(
            ClanMember.clan_id == clan.id,
            ClanMember.status == "active",
        )
    ) or 0)
    members = (await db.execute(
        select(ClanMember, User.username, User.avatar_url)
        .join(User, User.id == ClanMember.user_id)
        .where(ClanMember.clan_id == clan.id, ClanMember.status == "active")
        .order_by(
            case((ClanMember.role == "owner", 0), (ClanMember.role == "admin", 1), else_=2),
            ClanMember.joined_at.asc(),
        )
        .limit(100)
    )).all()
    is_manager = membership is not None and membership.status == "active" and membership.role in {"owner", "admin"}
    pending_count = 0
    if is_manager:
        pending_count = int(await db.scalar(
            select(func.count()).select_from(ClanMember).where(
                ClanMember.clan_id == clan.id,
                ClanMember.status == "pending",
            )
        ) or 0)
    return {
        "id": clan.id,
        "name": clan.name,
        "description": clan.description,
        "category": clan.category,
        "join_policy": clan.join_policy,
        "owner_id": clan.owner_id,
        "created_at": _utc(clan.created_at).isoformat() if clan.created_at else None,
        "member_count": member_count,
        "membership_status": membership.status if membership else None,
        "membership_role": membership.role if membership else None,
        "owner": {
            "id": clan.owner_id,
            "username": owner.username if owner else "",
            "avatar_url": owner.avatar_url if owner else "",
        },
        "members": [{
            "user_id": row[0].user_id,
            "role": row[0].role,
            "joined_at": _utc(row[0].joined_at).isoformat(),
            "username": row.username,
            "avatar_url": row.avatar_url,
        } for row in members],
        "pending_count": pending_count,
    }


async def _active_event_counts(db: AsyncSession, event_id: int) -> tuple[int, int, int]:
    going = int(await db.scalar(
        select(func.count()).select_from(ClanEventAttendee).where(
            ClanEventAttendee.event_id == event_id,
            ClanEventAttendee.status.in_({"going", "attended"}),
        )
    ) or 0)
    attended = int(await db.scalar(
        select(func.count()).select_from(ClanEventAttendee).where(
            ClanEventAttendee.event_id == event_id,
            ClanEventAttendee.status == "attended",
        )
    ) or 0)
    interested = int(await db.scalar(
        select(func.count()).select_from(ClanEventAttendee).where(
            ClanEventAttendee.event_id == event_id,
            ClanEventAttendee.status == "interested",
        )
    ) or 0)
    return going, attended, interested


async def _clan_event_json(db: AsyncSession, event: ClanEvent, viewer_id: int) -> dict[str, Any]:
    creator = await db.get(User, event.created_by)
    going, attended, _ = await _active_event_counts(db, event.id)
    attendance = await db.get(ClanEventAttendee, {"event_id": event.id, "user_id": viewer_id})
    attendees = (await db.execute(
        select(ClanEventAttendee, User.username, User.avatar_url)
        .join(User, User.id == ClanEventAttendee.user_id)
        .where(
            ClanEventAttendee.event_id == event.id,
            ClanEventAttendee.status.in_({"going", "attended"}),
        )
        .order_by(
            case((ClanEventAttendee.status == "attended", 0), else_=1),
            ClanEventAttendee.updated_at.asc(),
        )
        .limit(40)
    )).all()
    return {
        "id": event.id,
        "clan_id": event.clan_id,
        "created_by": event.created_by,
        "title": event.title,
        "description": event.description,
        "location_name": event.location_name,
        "latitude": event.latitude,
        "longitude": event.longitude,
        "starts_at": _utc(event.starts_at).isoformat(),
        "ends_at": _utc(event.ends_at).isoformat(),
        "capacity": event.capacity,
        "status": event.status,
        "created_at": _utc(event.created_at).isoformat(),
        "creator_username": creator.username if creator else "",
        "creator_avatar_url": creator.avatar_url if creator else "",
        "going_count": going,
        "attended_count": attended,
        "viewer_status": attendance.status if attendance else None,
        "attendees": [{
            "user_id": row[0].user_id,
            "status": row[0].status,
            "username": row.username,
            "avatar_url": row.avatar_url,
        } for row in attendees],
    }


async def _clan_mission_json(db: AsyncSession, mission: ClanMission, viewer_id: int) -> dict[str, Any]:
    creator = await db.get(User, mission.created_by)
    progress = int(await db.scalar(
        select(func.count()).select_from(ClanMissionContribution).where(
            ClanMissionContribution.mission_id == mission.id
        )
    ) or 0)
    viewer_contributed = await db.get(
        ClanMissionContribution,
        {"mission_id": mission.id, "user_id": viewer_id},
    ) is not None
    contributors = (await db.execute(
        select(ClanMissionContribution, User.username, User.avatar_url)
        .join(User, User.id == ClanMissionContribution.user_id)
        .where(ClanMissionContribution.mission_id == mission.id)
        .order_by(ClanMissionContribution.created_at.asc())
        .limit(30)
    )).all()
    return {
        "id": mission.id,
        "clan_id": mission.clan_id,
        "created_by": mission.created_by,
        "title": mission.title,
        "description": mission.description,
        "target_count": mission.target_count,
        "location_name": mission.location_name,
        "latitude": mission.latitude,
        "longitude": mission.longitude,
        "ends_at": _utc(mission.ends_at).isoformat(),
        "status": mission.status,
        "created_at": _utc(mission.created_at).isoformat(),
        "creator_username": creator.username if creator else "",
        "progress_count": progress,
        "viewer_contributed": viewer_contributed,
        "contributors": [{
            "user_id": row[0].user_id,
            "username": row.username,
            "avatar_url": row.avatar_url,
            "created_at": _utc(row[0].created_at).isoformat(),
        } for row in contributors],
    }


@router.get("/clans", tags=["clans"])
async def list_clans(
    q: str = "",
    scope: str = "all",
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    user = await _require_user(db, authorization)
    search = q.strip()[:80]
    if scope not in {"all", "mine"}:
        scope = "all"
    statement = (
        select(Clan)
        .where(Clan.status == "active")
        .where(or_(
            search == "",
            Clan.name.ilike(f"%{search}%"),
            Clan.description.ilike(f"%{search}%"),
            Clan.category.ilike(f"%{search}%"),
        ))
    )
    if scope == "mine":
        statement = statement.where(exists(
            select(ClanMember.clan_id).where(
                ClanMember.clan_id == Clan.id,
                ClanMember.user_id == user.id,
                ClanMember.status.in_({"active", "pending"}),
            )
        ))
    clans = (await db.scalars(statement.order_by(Clan.created_at.desc()).limit(100))).all()
    rows = [await _clan_json(db, clan, user.id) for clan in clans]
    rows.sort(key=lambda row: (
        0 if row["membership_status"] == "active" else 1,
        -row["member_count"],
        row["id"],
    ))
    return rows


@router.post("/clans", status_code=201, tags=["clans"])
async def create_clan(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"clan-create-user:{user.id}", limit=3, window_seconds=3600)
    name = _clean_text(payload.get("name"), minimum=3, maximum=40, label="Klan adı")
    description = str(payload.get("description", "")).strip()
    category = _clean_text(payload.get("category", "Genel"), minimum=2, maximum=32, label="Kategori")
    join_policy = str(payload.get("join_policy", "open")).strip()
    if len(description) > 300:
        raise _error(422, "Klan açıklaması en fazla 300 karakter olmalı.", "INVALID_CLAN_DESCRIPTION")
    if join_policy not in _JOIN_POLICIES:
        raise _error(422, "Klan katılım ayarı geçersiz.", "INVALID_CLAN_JOIN_POLICY")
    enforce_text_moderation(name, "clan name")
    enforce_text_moderation(description, "clan description")
    clan = Clan(
        owner_id=user.id,
        name=name,
        description=description,
        category=category,
        join_policy=join_policy,
        status="active",
    )
    db.add(clan)
    await db.flush()
    db.add(ClanMember(clan_id=clan.id, user_id=user.id, role="owner", status="active"))
    await db.commit()
    await db.refresh(clan)
    return {"ok": True, "clan": await _clan_json(db, clan, user.id)}


@router.get("/clans/{clan_id:int}", tags=["clans"])
async def clan_detail(
    clan_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    clan = await db.get(Clan, clan_id)
    if clan is None or clan.status != "active":
        raise _error(404, "Klan bulunamadı.", "CLAN_NOT_FOUND")
    return {"clan": await _clan_json(db, clan, user.id)}


@router.post("/clans/{clan_id:int}/join", tags=["clans"])
async def join_clan(
    clan_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    clan = await db.get(Clan, clan_id)
    if clan is None or clan.status != "active":
        raise _error(404, "Klan bulunamadı.", "CLAN_NOT_FOUND")
    existing = await _membership(db, clan_id, user.id)
    if existing is not None and existing.status == "active":
        return {"ok": True, "status": "active", "message": "Zaten bu klanın üyesisin."}
    status = "pending" if clan.join_policy == "approval" else "active"
    if existing is None:
        db.add(ClanMember(clan_id=clan_id, user_id=user.id, role="member", status=status))
    else:
        existing.role = "member"
        existing.status = status
        existing.joined_at = datetime.now(UTC)
        existing.updated_at = datetime.now(UTC)
    await db.commit()
    return {
        "ok": True,
        "status": status,
        "message": "Katılım isteğin klan yöneticilerine iletildi." if status == "pending" else "Klana katıldın.",
    }


@router.post("/clans/{clan_id:int}/leave", tags=["clans"])
async def leave_clan(
    clan_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    membership = await _membership(db, clan_id, user.id)
    if membership is None:
        raise _error(404, "Klan üyeliği bulunamadı.", "CLAN_MEMBERSHIP_NOT_FOUND")
    if membership.status == "active" and membership.role == "owner":
        raise _error(409, "Klan kurucusu klanı kapatmalı veya sahipliği devretmeli.", "CLAN_OWNER_CANNOT_LEAVE")
    canceled_request = membership.status == "pending"
    await db.delete(membership)
    await db.commit()
    return {"ok": True, "left": True, "canceled_request": canceled_request}


@router.post("/clans/{clan_id:int}/close", tags=["clans"])
async def close_clan(
    clan_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    membership = await _active_membership(db, clan_id, user.id)
    if membership.role != "owner":
        raise _error(403, "Bir klanı yalnızca kurucusu kapatabilir.", "CLAN_OWNER_REQUIRED")
    clan = await db.get(Clan, clan_id)
    await db.delete(clan)
    await db.commit()
    return {"ok": True, "closed": True}


@router.get("/clans/{clan_id:int}/messages", tags=["clans"])
async def list_clan_messages(
    clan_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    user = await _require_user(db, authorization)
    await _active_membership(db, clan_id, user.id)
    rows = (await db.execute(
        select(ClanMessage, User.username, User.avatar_url)
        .join(User, User.id == ClanMessage.user_id)
        .where(ClanMessage.clan_id == clan_id)
        .order_by(ClanMessage.id.desc())
        .limit(80)
    )).all()
    result = []
    for row in reversed(rows):
        result.append({
            "id": row[0].id,
            "clan_id": row[0].clan_id,
            "user_id": row[0].user_id,
            "body": row[0].body,
            "created_at": _utc(row[0].created_at).isoformat(),
            "username": row.username,
            "avatar_url": row.avatar_url,
        })
    return result


@router.post("/clans/{clan_id:int}/messages", tags=["clans"])
async def send_clan_message(
    clan_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await _active_membership(db, clan_id, user.id)
    await enforce_rate_limit(db, f"clan-message-user:{user.id}", limit=90, window_seconds=3600)
    body = _clean_text(payload.get("body"), minimum=1, maximum=1000, label="Klan mesajı")
    enforce_text_moderation(body, "clan message")
    row = ClanMessage(clan_id=clan_id, user_id=user.id, body=body)
    db.add(row)
    await db.commit()
    await db.refresh(row)
    return {"ok": True, "id": row.id}


@router.get("/clans/{clan_id:int}/requests", tags=["clans"])
async def list_clan_requests(
    clan_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    user = await _require_user(db, authorization)
    await _manager(db, clan_id, user.id)
    rows = (await db.execute(
        select(ClanMember, User.username, User.avatar_url)
        .join(User, User.id == ClanMember.user_id)
        .where(ClanMember.clan_id == clan_id, ClanMember.status == "pending")
        .order_by(ClanMember.joined_at.asc())
        .limit(100)
    )).all()
    return [{
        "user_id": row[0].user_id,
        "username": row.username,
        "avatar_url": row.avatar_url,
        "requested_at": _utc(row[0].joined_at).isoformat(),
    } for row in rows]


@router.post("/clans/{clan_id:int}/requests/{target_user_id:int}", tags=["clans"])
async def review_clan_request(
    clan_id: int,
    target_user_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    await _manager(db, clan_id, user.id)
    decision = str(payload.get("decision", ""))
    if decision not in {"approve", "reject"} or target_user_id <= 0:
        raise _error(422, "Katılım isteği kararı geçersiz.", "INVALID_CLAN_REQUEST_DECISION")
    pending = await db.get(ClanMember, {"clan_id": clan_id, "user_id": target_user_id})
    if pending is None or pending.status != "pending":
        raise _error(404, "Bekleyen katılım isteği bulunamadı.", "CLAN_REQUEST_NOT_FOUND")
    if decision == "approve":
        pending.status = "active"
        pending.joined_at = datetime.now(UTC)
        pending.updated_at = datetime.now(UTC)
        await db.commit()
        return {"ok": True, "approved": True}
    await db.delete(pending)
    await db.commit()
    return {"ok": True, "rejected": True}


@router.post("/clans/{clan_id:int}/members/{target_user_id:int}/role", tags=["clans"])
async def set_clan_member_role(
    clan_id: int,
    target_user_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    membership = await _active_membership(db, clan_id, user.id)
    if membership.role != "owner":
        raise _error(403, "Yönetici atamasını yalnızca klan kurucusu yapabilir.", "CLAN_OWNER_REQUIRED")
    role = str(payload.get("role", ""))
    if role not in {"admin", "member"} or target_user_id == user.id:
        raise _error(422, "Klan rolü geçersiz.", "INVALID_CLAN_ROLE")
    target = await _membership(db, clan_id, target_user_id)
    if target is None or target.status != "active" or target.role == "owner":
        raise _error(404, "Aktif klan üyesi bulunamadı.", "CLAN_MEMBER_NOT_FOUND")
    target.role = role
    target.updated_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True, "role": role}


@router.post("/clans/{clan_id:int}/members/{target_user_id:int}/remove", tags=["clans"])
async def remove_clan_member(
    clan_id: int,
    target_user_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    await _manager(db, clan_id, user.id)
    target = await _membership(db, clan_id, target_user_id)
    if target is None or target.status != "active":
        raise _error(404, "Aktif üye bulunamadı.", "CLAN_MEMBER_NOT_FOUND")
    if target.role in {"owner", "admin"} or target_user_id == user.id:
        raise _error(403, "Kurucu veya yönetici bu işlemle çıkarılamaz.", "CLAN_MEMBER_PROTECTED")
    await db.delete(target)
    await db.commit()
    return {"ok": True, "removed": True}


async def _expire_clan_missions(db: AsyncSession, clan_id: int) -> None:
    await db.execute(
        update(ClanMission)
        .where(
            ClanMission.clan_id == clan_id,
            ClanMission.status == "active",
            ClanMission.ends_at < datetime.now(UTC),
        )
        .values(status="expired", updated_at=datetime.now(UTC))
    )


@router.get("/clans/{clan_id:int}/activities", tags=["clan-activities"])
async def get_clan_activities(
    clan_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await _active_membership(db, clan_id, user.id)
    await _expire_clan_missions(db, clan_id)
    event_rows = (await db.scalars(
        select(ClanEvent).where(
            ClanEvent.clan_id == clan_id,
            ClanEvent.status == "active",
        )
        .order_by(
            case((ClanEvent.starts_at >= datetime.now(UTC), 0), else_=1),
            ClanEvent.starts_at.asc(),
            ClanEvent.id.desc(),
        )
        .limit(60)
    )).all()
    mission_rows = (await db.scalars(
        select(ClanMission).where(
            ClanMission.clan_id == clan_id,
            ClanMission.status.in_({"active", "completed", "expired"}),
        )
        .order_by(
            case((ClanMission.status == "active", 0), (ClanMission.status == "completed", 1), else_=2),
            ClanMission.ends_at.asc(),
            ClanMission.id.desc(),
        )
        .limit(60)
    )).all()
    return {
        "events": [await _clan_event_json(db, row, user.id) for row in event_rows],
        "missions": [await _clan_mission_json(db, row, user.id) for row in mission_rows],
    }


@router.post("/clans/{clan_id:int}/events", status_code=201, tags=["clan-activities"])
async def create_clan_event(
    clan_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await _active_membership(db, clan_id, user.id)
    await enforce_rate_limit(db, f"clan-event-create:{user.id}", limit=12, window_seconds=3600)
    title = _clean_text(payload.get("title"), minimum=3, maximum=70, label="Etkinlik adı")
    description = str(payload.get("description", "")).strip()
    location_name = _clean_text(payload.get("location_name"), minimum=2, maximum=140, label="Buluşma yeri")
    if len(description) > 500:
        raise _error(422, "Etkinlik açıklaması en fazla 500 karakter olmalı.", "INVALID_CLAN_EVENT")
    enforce_text_moderation(title, "clan event title")
    enforce_text_moderation(description, "clan event description")
    enforce_text_moderation(location_name, "clan event location")
    try:
        latitude = float(payload.get("latitude"))
        longitude = float(payload.get("longitude"))
    except (TypeError, ValueError):
        raise _error(422, "Etkinlik için koordinatlar gerekli.", "INVALID_CLAN_EVENT") from None
    starts_at = _parse_datetime(payload.get("starts_at"), "Başlangıç")
    ends_at = _parse_datetime(payload.get("ends_at"), "Bitiş")
    now = datetime.now(UTC)
    try:
        capacity = int(payload["capacity"]) if payload.get("capacity") not in (None, "") else None
    except (TypeError, ValueError):
        capacity = -1
    if (
        not math.isfinite(latitude) or not -90 <= latitude <= 90
        or not math.isfinite(longitude) or not -180 <= longitude <= 180
        or starts_at <= now or starts_at > now + timedelta(days=180)
        or ends_at <= starts_at or ends_at > starts_at + timedelta(hours=72)
        or (capacity is not None and not 2 <= capacity <= 500)
    ):
        raise _error(422, "Etkinlik konumu, tarihi veya katılımcı sınırı geçersiz.", "INVALID_CLAN_EVENT")
    event = ClanEvent(
        clan_id=clan_id,
        created_by=user.id,
        title=title,
        description=description,
        location_name=location_name,
        latitude=latitude,
        longitude=longitude,
        starts_at=starts_at,
        ends_at=ends_at,
        capacity=capacity,
        status="active",
    )
    db.add(event)
    await db.commit()
    await db.refresh(event)
    return {"ok": True, "id": event.id}


@router.post("/clans/{clan_id:int}/events/{event_id:int}/rsvp", tags=["clan-activities"])
async def rsvp_clan_event(
    clan_id: int,
    event_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await _active_membership(db, clan_id, user.id)
    await enforce_rate_limit(db, f"clan-event-rsvp:{user.id}", limit=120, window_seconds=3600)
    status = str(payload.get("status", ""))
    if status not in _EVENT_STATUSES:
        raise _error(422, "Etkinlik katılım durumu geçersiz.", "INVALID_CLAN_EVENT_RSVP")
    event = await db.scalar(
        select(ClanEvent).where(
            ClanEvent.id == event_id,
            ClanEvent.clan_id == clan_id,
        ).with_for_update().limit(1)
    )
    if event is None or event.status != "active":
        raise _error(404, "Etkinlik bulunamadı veya kapatılmış.", "CLAN_EVENT_NOT_FOUND")
    if _utc(event.starts_at) <= datetime.now(UTC):
        raise _error(409, "Başlamış etkinliğe yeni katılım alınmıyor.", "CLAN_EVENT_ALREADY_STARTED")
    attendance = await db.get(ClanEventAttendee, {"event_id": event_id, "user_id": user.id})
    if status == "cancel":
        if attendance is not None:
            await db.delete(attendance)
        await db.commit()
        return {"ok": True, "status": "none"}
    if status == "going" and event.capacity is not None:
        count = int(await db.scalar(
            select(func.count()).select_from(ClanEventAttendee).where(
                ClanEventAttendee.event_id == event_id,
                ClanEventAttendee.status.in_({"going", "attended"}),
                ClanEventAttendee.user_id != user.id,
            )
        ) or 0)
        if count >= event.capacity:
            raise _error(409, "Etkinlik katılımcı sınırına ulaştı.", "CLAN_EVENT_CAPACITY_FULL")
    if attendance is None:
        attendance = ClanEventAttendee(
            event_id=event_id,
            clan_id=clan_id,
            user_id=user.id,
            status=status,
        )
        db.add(attendance)
    else:
        attendance.status = status
        attendance.updated_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True, "status": status}


@router.post("/clans/{clan_id:int}/events/{event_id:int}/cancel", tags=["clan-activities"])
async def cancel_clan_event(
    clan_id: int,
    event_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    membership = await _active_membership(db, clan_id, user.id)
    event = await db.get(ClanEvent, event_id)
    if event is None or event.clan_id != clan_id or event.status != "active":
        raise _error(404, "Etkinlik bulunamadı veya zaten kapatılmış.", "CLAN_EVENT_NOT_FOUND")
    if event.created_by != user.id and membership.role not in {"owner", "admin"}:
        raise _error(403, "Bu etkinliği kapatma yetkin yok.", "CLAN_EVENT_FORBIDDEN")
    event.status = "cancelled"
    event.updated_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True, "cancelled": True}


@router.post("/clans/{clan_id:int}/events/{event_id:int}/attendance", tags=["clan-activities"])
async def confirm_clan_event_attendance(
    clan_id: int,
    event_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    await _manager(db, clan_id, user.id)
    try:
        target_user_id = int(payload.get("user_id", 0))
    except (TypeError, ValueError):
        target_user_id = 0
    event = await db.get(ClanEvent, event_id)
    if event is None or event.clan_id != clan_id or event.status != "active":
        raise _error(404, "Etkinlik bulunamadı veya kapatılmış.", "CLAN_EVENT_NOT_FOUND")
    if _utc(event.starts_at) > datetime.now(UTC):
        raise _error(409, "Etkinlik başlamadan katılım doğrulanamaz.", "CLAN_EVENT_NOT_STARTED")
    await _active_membership(db, clan_id, target_user_id)
    row = await db.scalar(select(ClanEventAttendee).where(
        ClanEventAttendee.event_id == event_id,
        ClanEventAttendee.clan_id == clan_id,
        ClanEventAttendee.user_id == target_user_id,
        ClanEventAttendee.status == "going",
    ))
    if row is None:
        raise _error(404, "Doğrulanacak etkinlik katılımı bulunamadı.", "CLAN_EVENT_ATTENDANCE_NOT_FOUND")
    row.status = "attended"
    row.updated_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True, "attended": True}


@router.post("/clans/{clan_id:int}/missions", status_code=201, tags=["clan-activities"])
async def create_clan_mission(
    clan_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await _manager(db, clan_id, user.id)
    await enforce_rate_limit(db, f"clan-mission-create:{user.id}", limit=10, window_seconds=3600)
    title = _clean_text(payload.get("title"), minimum=3, maximum=70, label="Görev adı")
    description = str(payload.get("description", "")).strip()
    location_name = str(payload.get("location_name", "")).strip()
    if len(description) > 500 or len(location_name) > 140:
        raise _error(422, "Görev açıklaması veya konum adı çok uzun.", "INVALID_CLAN_MISSION")
    enforce_text_moderation(title, "clan mission title")
    enforce_text_moderation(description, "clan mission description")
    enforce_text_moderation(location_name, "clan mission location")
    raw_lat, raw_lng = payload.get("latitude"), payload.get("longitude")
    if (raw_lat in (None, "")) != (raw_lng in (None, "")) or (raw_lat in (None, "")) != (location_name == ""):
        raise _error(422, "Görev konumu adı ve harita koordinatı birlikte eklenmeli.", "INVALID_CLAN_MISSION_LOCATION")
    latitude = longitude = None
    if raw_lat not in (None, ""):
        try:
            latitude, longitude = float(raw_lat), float(raw_lng)
        except (TypeError, ValueError):
            raise _error(422, "Görev koordinatları geçersiz.", "INVALID_CLAN_MISSION_LOCATION") from None
        if (
            len(location_name) < 2
            or not math.isfinite(latitude) or not -90 <= latitude <= 90
            or not math.isfinite(longitude) or not -180 <= longitude <= 180
        ):
            raise _error(422, "Görev koordinatları geçersiz.", "INVALID_CLAN_MISSION_LOCATION")
    try:
        target_count = int(payload.get("target_count"))
    except (TypeError, ValueError):
        target_count = 0
    ends_at = _parse_datetime(payload.get("ends_at"), "Son katılım")
    if target_count < 2 or target_count > 500 or ends_at <= datetime.now(UTC) or ends_at > datetime.now(UTC) + timedelta(days=90):
        raise _error(422, "Ortak görev hedefi veya bitiş tarihi geçersiz.", "INVALID_CLAN_MISSION")
    mission = ClanMission(
        clan_id=clan_id,
        created_by=user.id,
        title=title,
        description=description,
        target_count=target_count,
        location_name=location_name or None,
        latitude=latitude,
        longitude=longitude,
        ends_at=ends_at,
        status="active",
    )
    db.add(mission)
    await db.commit()
    await db.refresh(mission)
    return {"ok": True, "id": mission.id}


def _distance_meters(latitude1: float, longitude1: float, latitude2: float, longitude2: float) -> float:
    radius = 6_371_000.0
    lat1, lat2 = math.radians(latitude1), math.radians(latitude2)
    delta_lat = math.radians(latitude2 - latitude1)
    delta_lon = math.radians(longitude2 - longitude1)
    haversine = (
        math.sin(delta_lat / 2) ** 2
        + math.cos(lat1) * math.cos(lat2) * math.sin(delta_lon / 2) ** 2
    )
    return radius * 2 * math.asin(min(1.0, math.sqrt(haversine)))


@router.post("/clans/{clan_id:int}/missions/{mission_id:int}/contribute", tags=["clan-activities"])
async def contribute_clan_mission(
    clan_id: int,
    mission_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await _active_membership(db, clan_id, user.id)
    await enforce_rate_limit(db, f"clan-mission-contribute:{user.id}", limit=40, window_seconds=3600)
    mission = await db.scalar(
        select(ClanMission).where(
            ClanMission.id == mission_id,
            ClanMission.clan_id == clan_id,
        ).with_for_update().limit(1)
    )
    if mission is None or mission.status != "active":
        raise _error(409, "Ortak görev aktif değil.", "CLAN_MISSION_NOT_ACTIVE")
    if _utc(mission.ends_at) <= datetime.now(UTC):
        mission.status = "expired"
        mission.updated_at = datetime.now(UTC)
        await db.commit()
        raise _error(409, "Bu ortak görevin süresi dolmuş.", "CLAN_MISSION_EXPIRED")
    if mission.latitude is not None and mission.longitude is not None:
        try:
            latitude = float(payload.get("latitude"))
            longitude = float(payload.get("longitude"))
            accuracy = float(payload.get("accuracy")) if payload.get("accuracy") not in (None, "") else None
        except (TypeError, ValueError):
            raise _error(422, "Görev konumu için güncel GPS konumu gerekli.", "INVALID_CLAN_MISSION_LOCATION") from None
        if (
            not math.isfinite(latitude) or not -90 <= latitude <= 90
            or not math.isfinite(longitude) or not -180 <= longitude <= 180
            or (accuracy is not None and (not math.isfinite(accuracy) or accuracy < 0 or accuracy > 200))
        ):
            raise _error(422, "Konum doğruluğu yeterli değil.", "INVALID_CLAN_MISSION_LOCATION")
        if _distance_meters(mission.latitude, mission.longitude, latitude, longitude) > 250:
            raise _error(403, "Görev konumunun 250 metre yakınında olmalısın.", "CLAN_MISSION_GEOFENCE_FAILED")

    dialect = db.bind.dialect.name if db.bind is not None else ""
    values = {"mission_id": mission_id, "clan_id": clan_id, "user_id": user.id}
    statement = (
        pg_insert(ClanMissionContribution).values(**values).on_conflict_do_nothing(
            index_elements=[ClanMissionContribution.mission_id, ClanMissionContribution.user_id]
        )
        if dialect == "postgresql"
        else sqlite_insert(ClanMissionContribution).values(**values).on_conflict_do_nothing(
            index_elements=[ClanMissionContribution.mission_id, ClanMissionContribution.user_id]
        )
    )
    result = await db.execute(statement)
    already_contributed = (result.rowcount or 0) == 0
    progress = int(await db.scalar(
        select(func.count()).select_from(ClanMissionContribution).where(
            ClanMissionContribution.mission_id == mission_id
        )
    ) or 0)
    completed = progress >= mission.target_count
    if completed:
        mission.status = "completed"
        mission.updated_at = datetime.now(UTC)
    await db.commit()
    return {
        "ok": True,
        "already_contributed": already_contributed,
        "progress_count": progress,
        "target_count": mission.target_count,
        "status": "completed" if completed else "active",
    }


@router.post("/clans/{clan_id:int}/missions/{mission_id:int}/cancel", tags=["clan-activities"])
async def cancel_clan_mission(
    clan_id: int,
    mission_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    await _manager(db, clan_id, user.id)
    result = await db.execute(
        update(ClanMission)
        .where(
            ClanMission.id == mission_id,
            ClanMission.clan_id == clan_id,
            ClanMission.status == "active",
        )
        .values(status="cancelled", updated_at=datetime.now(UTC))
    )
    if result.rowcount != 1:
        raise _error(404, "Aktif ortak görev bulunamadı.", "CLAN_MISSION_NOT_FOUND")
    await db.commit()
    return {"ok": True, "cancelled": True}


@router.get("/map/clan-events", tags=["clan-activities"])
async def list_clan_map_events(
    south: float = Query(...),
    west: float = Query(...),
    north: float = Query(...),
    east: float = Query(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    if (
        not all(math.isfinite(v) for v in (south, west, north, east))
        or south < -90 or north > 90 or south >= north
        or west < -180 or west > 180 or east < -180 or east > 180
    ):
        raise _error(422, "Harita koordinatları geçersiz.", "INVALID_CLAN_MAP_QUERY")
    longitude = (
        ClanEvent.longitude.between(west, east)
        if west <= east
        else or_(ClanEvent.longitude >= west, ClanEvent.longitude <= east)
    )
    visible_membership = exists(
        select(ClanMember.clan_id).where(
            ClanMember.clan_id == Clan.id,
            ClanMember.user_id == user.id,
            ClanMember.status == "active",
        )
    )
    rows = (await db.execute(
        select(ClanEvent, Clan)
        .join(Clan, Clan.id == ClanEvent.clan_id)
        .where(
            Clan.status == "active",
            ClanEvent.status == "active",
            ClanEvent.ends_at >= datetime.now(UTC),
            or_(Clan.join_policy == "open", visible_membership),
            ClanEvent.latitude.between(south, north),
            longitude,
        )
        .order_by(ClanEvent.starts_at.asc(), ClanEvent.id.asc())
        .limit(120)
    )).all()
    events = []
    for event, clan in rows:
        if await _blocked_clan_owner(db, user.id, clan.owner_id):
            continue
        going, _, _ = await _active_event_counts(db, event.id)
        membership = await _membership(db, clan.id, user.id)
        attendance = await db.get(ClanEventAttendee, {"event_id": event.id, "user_id": user.id})
        events.append({
            "event_id": event.id,
            "clan_id": event.clan_id,
            "title": event.title,
            "description": event.description,
            "location_name": event.location_name,
            "latitude": event.latitude,
            "longitude": event.longitude,
            "starts_at": _utc(event.starts_at).isoformat(),
            "ends_at": _utc(event.ends_at).isoformat(),
            "capacity": event.capacity,
            "clan_name": clan.name,
            "clan_category": clan.category,
            "join_policy": clan.join_policy,
            "member_count": int(await db.scalar(
                select(func.count()).select_from(ClanMember).where(
                    ClanMember.clan_id == clan.id,
                    ClanMember.status == "active",
                )
            ) or 0),
            "going_count": going,
            "membership_status": membership.status if membership else None,
            "viewer_status": attendance.status if attendance else None,
        })
    return {"events": events}


async def _blocked_clan_owner(db: AsyncSession, viewer_id: int, owner_id: int) -> bool:
    if viewer_id <= 0 or owner_id <= 0 or viewer_id == owner_id:
        return False
    return bool(await db.scalar(
        select(UserBlock.blocker_id).where(or_(
            and_(UserBlock.blocker_id == viewer_id, UserBlock.blocked_id == owner_id),
            and_(UserBlock.blocker_id == owner_id, UserBlock.blocked_id == viewer_id),
        )).limit(1)
    ))
