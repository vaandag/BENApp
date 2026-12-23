from datetime import UTC, datetime, timedelta
import math
from typing import Any
from urllib.parse import urlparse

from fastapi import APIRouter, Body, Depends, Header, HTTPException, Query, Request
from sqlalchemy import and_, delete, func, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.api.routes.memories import (
    _optional_user_id,
    _require_user,
    _validate_bounds,
)
from app.config import get_settings
from app.database import get_db
from app.models.connect import Notification
from app.models.identity import User
from app.models.social import ContentReport, UserBlock
from app.models.world import (
    FeaturedPlace,
    MapAdCampaign,
    WorldEvent,
    WorldEventAttendee,
    WorldEventChatMessage,
    WorldEventReminder,
)
from app.services.content_filter import enforce_text_moderation
from app.services.rate_limits import enforce_rate_limit

router = APIRouter()


def _error(status_code: int, message: str, code: str) -> HTTPException:
    return HTTPException(status_code=status_code, detail={"message": message, "code": code})


def _admins() -> set[int]:
    return {
        int(value.strip())
        for value in get_settings().admin_user_ids.split(",")
        if value.strip().isdigit() and int(value.strip()) > 0
    }


async def _admin(authorization: str | None, db: AsyncSession) -> User:
    user = await _require_user(db, authorization)
    if user.id not in _admins():
        raise _error(403, "Yönetici yetkisi gerekli.", "ADMIN_FORBIDDEN")
    return user


def _as_utc(value: datetime) -> datetime:
    if value.tzinfo is None:
        return value.replace(tzinfo=UTC)
    return value.astimezone(UTC)


def _parse_datetime(value: Any) -> datetime | None:
    if not isinstance(value, str):
        return None
    try:
        parsed = datetime.fromisoformat(value.strip().replace("Z", "+00:00"))
    except ValueError:
        return None
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=UTC)
    return parsed.astimezone(UTC)



async def _blocked_pair(db: AsyncSession, first_id: int, second_id: int) -> bool:
    if first_id <= 0 or second_id <= 0 or first_id == second_id:
        return False
    return bool(await db.scalar(
        select(UserBlock.blocker_id).where(or_(
            and_(UserBlock.blocker_id == first_id, UserBlock.blocked_id == second_id),
            and_(UserBlock.blocker_id == second_id, UserBlock.blocked_id == first_id),
        )).limit(1)
    ))


def _in_bounds(lat: float, lng: float, bounds: tuple[float, float, float, float]) -> bool:
    south, west, north, east = bounds
    lon_ok = west <= lng <= east if west <= east else (lng >= west or lng <= east)
    return south <= lat <= north and lon_ok



def _require_https_url(value: str, label: str, max_length: int = 500) -> None:
    if not value:
        return
    parsed = urlparse(value)
    if len(value) > max_length or parsed.scheme.lower() != "https" or not parsed.netloc:
        raise _error(422, f"{label} adresi HTTPS olmalı.", "INVALID_WORLD_URL")


def _event_json(
    event: WorldEvent,
    organizer: User,
    going_count: int = 0,
    interested_count: int = 0,
    viewer_status: str | None = None,
) -> dict[str, Any]:
    return {
        "id": event.id,
        "event_id": event.id,
        "organizer_id": event.organizer_id,
        "organizer_username": organizer.username,
        "organizer_avatar_url": organizer.avatar_url,
        "title": event.title,
        "description": event.description,
        "category": event.category,
        "location_name": event.location_name,
        "latitude": event.latitude,
        "longitude": event.longitude,
        "capacity": event.capacity,
        "moderation_note": event.moderation_note,
        "starts_at": _as_utc(event.starts_at).isoformat(),
        "ends_at": _as_utc(event.ends_at).isoformat(),
        "status": event.status,
        "going_count": going_count,
        "interested_count": interested_count,
        "attendee_count": going_count,
        "viewer_status": viewer_status,
        "my_rsvp": viewer_status,
        "created_at": _as_utc(event.created_at).isoformat() if event.created_at else None,
    }


async def _event_counts(db: AsyncSession, event_id: int) -> tuple[int, int]:
    going = int(await db.scalar(
        select(func.count()).select_from(WorldEventAttendee).where(
            WorldEventAttendee.event_id == event_id,
            WorldEventAttendee.status == "going",
        )
    ) or 0)
    interested = int(await db.scalar(
        select(func.count()).select_from(WorldEventAttendee).where(
            WorldEventAttendee.event_id == event_id,
            WorldEventAttendee.status == "interested",
        )
    ) or 0)
    return going, interested


async def _event_with_organizer(db: AsyncSession, event_id: int):
    return (
        await db.execute(
            select(WorldEvent, User)
            .join(User, User.id == WorldEvent.organizer_id)
            .where(WorldEvent.id == event_id)
            .limit(1)
        )
    ).first()


async def _schedule_event_reminders(db: AsyncSession, event: WorldEvent) -> None:
    starts_at = _as_utc(event.starts_at)
    now = datetime.now(UTC)
    user_ids = list(await db.scalars(
        select(WorldEventAttendee.user_id).where(
            WorldEventAttendee.event_id == event.id,
            WorldEventAttendee.status == "going",
        )
    ))
    for user_id in user_ids:
        for reminder_type, delta in (("24h", timedelta(hours=24)), ("1h", timedelta(hours=1))):
            due_at = starts_at - delta
            if due_at <= now:
                continue
            reminder = await db.scalar(select(WorldEventReminder).where(
                WorldEventReminder.event_id == event.id,
                WorldEventReminder.user_id == user_id,
                WorldEventReminder.reminder_type == reminder_type,
            ).limit(1))
            if reminder is None:
                db.add(WorldEventReminder(
                    event_id=event.id,
                    user_id=user_id,
                    reminder_type=reminder_type,
                    due_at=due_at,
                ))
            else:
                reminder.due_at = due_at
                reminder.delivered_at = None


@router.get("/world/events", tags=["world"])
async def list_world_events(
    request: Request,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    viewer_id = await _optional_user_id(db, authorization)
    bounds = _validate_bounds(request.query_params)
    south, west, north, east = bounds
    longitude = WorldEvent.lng.between(west, east) if west <= east else or_(WorldEvent.lng >= west, WorldEvent.lng <= east)
    rows = (
        await db.execute(
            select(WorldEvent, User)
            .join(User, User.id == WorldEvent.organizer_id)
            .where(
                WorldEvent.status == "active",
                WorldEvent.ends_at > datetime.now(UTC),
                WorldEvent.lat.between(south, north),
                longitude,
            )
            .order_by(WorldEvent.starts_at.asc())
            .limit(120)
        )
    ).all()
    if viewer_id > 0:
        visible = []
        for event, organizer in rows:
            blocked = await db.scalar(
                select(func.count()).select_from(UserBlock).where(
                    or_(
                        and_(UserBlock.blocker_id == viewer_id, UserBlock.blocked_id == event.organizer_id),
                        and_(UserBlock.blocker_id == event.organizer_id, UserBlock.blocked_id == viewer_id),
                    )
                )
            )
            if not blocked:
                visible.append((event, organizer))
        rows = visible
    results = []
    for event, organizer in rows:
        going_count, interested_count = await _event_counts(db, event.id)
        results.append(_event_json(event, organizer, going_count, interested_count))
    return {"ok": True, "items": results}


@router.post("/world/events", status_code=201, tags=["world"])
async def propose_world_event(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"world-event-create:{user.id}", limit=5, window_seconds=3600)
    title = str(payload.get("title", "")).strip()
    description = str(payload.get("description", "")).strip()
    category = str(payload.get("category", "other")).strip().lower()
    location_name = str(payload.get("location_name", "")).strip()
    try:
        latitude, longitude = float(payload.get("latitude")), float(payload.get("longitude"))
        capacity = int(payload["capacity"]) if payload.get("capacity") not in (None, "") else None
    except (TypeError, ValueError):
        raise _error(422, "Etkinlik koordinatları veya katılımcı sınırı geçersiz.", "INVALID_WORLD_EVENT") from None
    starts_at = _parse_datetime(payload.get("starts_at"))
    ends_at = _parse_datetime(payload.get("ends_at"))
    now = datetime.now(UTC)
    if (
        len(title) < 3 or len(title) > 90 or len(description) > 2000
        or category not in {"concert", "festival", "meetup", "exhibition", "sports", "walking", "workshop", "community", "other"}
        or len(location_name) < 2 or len(location_name) > 160
        or not math.isfinite(latitude) or not -90 <= latitude <= 90
        or not math.isfinite(longitude) or not -180 <= longitude <= 180
        or starts_at is None or ends_at is None
        or starts_at <= now or starts_at > now + timedelta(days=365)
        or ends_at <= starts_at or ends_at > starts_at + timedelta(days=7)
        or (capacity is not None and not 2 <= capacity <= 100000)
    ):
        raise _error(422, "Etkinlik bilgileri geçersiz.", "INVALID_WORLD_EVENT")
    for value, context in (
        (title, "world event title"),
        (description, "world event description"),
        (location_name, "world event location"),
    ):
        enforce_text_moderation(value, context)
    event = WorldEvent(
        organizer_id=user.id,
        title=title,
        description=description,
        category=category,
        location_name=location_name,
        latitude=latitude,
        longitude=longitude,
        starts_at=starts_at,
        ends_at=ends_at,
        capacity=capacity,
        status="pending",
    )
    db.add(event)
    await db.commit()
    await db.refresh(event)
    return {"ok": True, "id": event.id, "status": "pending", "message": "Etkinlik önerin incelemeye alındı."}


@router.get("/world/events/{event_id:int}", tags=["world"])
async def world_event_detail(
    event_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    viewer_id = await _optional_user_id(db, authorization)
    row = await _event_with_organizer(db, event_id)
    if row is None:
        raise _error(404, "Etkinlik bulunamadı.", "WORLD_EVENT_NOT_FOUND")
    event, organizer = row
    if event.status != "active" and event.organizer_id != viewer_id:
        attendee = await db.get(WorldEventAttendee, {"event_id": event_id, "user_id": viewer_id}) if viewer_id > 0 else None
        if attendee is None:
            raise _error(404, "Etkinlik bulunamadı.", "WORLD_EVENT_NOT_FOUND")
    if viewer_id > 0 and await _blocked_pair(db, viewer_id, event.organizer_id):
        raise _error(404, "Etkinlik bulunamadı.", "WORLD_EVENT_NOT_FOUND")
    attendance = await db.get(WorldEventAttendee, {"event_id": event_id, "user_id": viewer_id}) if viewer_id > 0 else None
    going_count, interested_count = await _event_counts(db, event.id)
    result = _event_json(
        event, organizer, going_count, interested_count,
        attendance.status if attendance else None,
    )
    return {"ok": True, "event": result}


@router.post("/world/events/{event_id:int}/edit", tags=["world"])
async def edit_world_event(
    event_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"world-event-edit:{user.id}", limit=20, window_seconds=3600)
    event = await db.scalar(
        select(WorldEvent).where(WorldEvent.id == event_id).with_for_update().limit(1)
    )
    if event is None:
        raise _error(404, "Etkinlik bulunamadı.", "WORLD_EVENT_NOT_FOUND")
    if event.organizer_id != user.id:
        raise _error(403, "Yalnızca etkinliği düzenleyen kişi değişiklik yapabilir.", "WORLD_EVENT_FORBIDDEN")
    if event.status not in {"pending", "active"} or _as_utc(event.starts_at) <= datetime.now(UTC):
        raise _error(409, "Bu etkinlik artık düzenlenemez.", "WORLD_EVENT_EDIT_LOCKED")

    title = str(payload.get("title", "")).strip()
    description = str(payload.get("description", "")).strip()
    category = str(payload.get("category", "")).strip().lower()
    location_name = str(payload.get("location_name", "")).strip()
    try:
        latitude, longitude = float(payload.get("latitude")), float(payload.get("longitude"))
        capacity = int(payload["capacity"]) if payload.get("capacity") not in (None, "") else None
    except (TypeError, ValueError):
        raise _error(422, "Etkinlik koordinatları veya katılımcı sınırı geçersiz.", "INVALID_WORLD_EVENT") from None
    starts_at = _parse_datetime(payload.get("starts_at"))
    ends_at = _parse_datetime(payload.get("ends_at"))
    now = datetime.now(UTC)
    if (
        len(title) < 3 or len(title) > 90 or len(description) > 2000
        or category not in {"concert", "festival", "meetup", "exhibition", "sports", "walking", "workshop", "community", "other"}
        or len(location_name) < 2 or len(location_name) > 160
        or not math.isfinite(latitude) or not -90 <= latitude <= 90
        or not math.isfinite(longitude) or not -180 <= longitude <= 180
        or starts_at is None or ends_at is None
        or starts_at <= now or starts_at > now + timedelta(days=365)
        or ends_at <= starts_at or ends_at > starts_at + timedelta(days=7)
        or (capacity is not None and not 2 <= capacity <= 100000)
    ):
        raise _error(422, "Etkinlik değişiklikleri geçersiz.", "INVALID_WORLD_EVENT")
    if (
        location_name != event.location_name
        or abs(latitude - event.latitude) > 0.0000001
        or abs(longitude - event.longitude) > 0.0000001
    ):
        raise _error(409, "Etkinlik konumu bu düzenleme akışında değiştirilemez.", "WORLD_EVENT_LOCATION_LOCKED")
    if capacity is not None:
        going_count = int(await db.scalar(
            select(func.count()).select_from(WorldEventAttendee).where(
                WorldEventAttendee.event_id == event_id,
                WorldEventAttendee.status == "going",
            )
        ) or 0)
        if capacity < going_count:
            raise _error(409, "Katılımcı sınırı mevcut katılımcı sayısından düşük olamaz.", "WORLD_EVENT_CAPACITY_TOO_LOW")
    for value, context in ((title, "world event title"), (description, "world event description")):
        enforce_text_moderation(value, context)
    event.title = title
    event.description = description
    event.category = category
    event.starts_at = starts_at
    event.ends_at = ends_at
    event.capacity = capacity
    event.status = "pending"
    event.moderation_note = "Organizatör güncellemesi yeniden inceleme bekliyor."
    event.reviewed_by = None
    event.reviewed_at = None
    event.updated_at = now
    await db.execute(delete(WorldEventReminder).where(WorldEventReminder.event_id == event_id))
    await db.commit()
    return {"ok": True, "updated": True, "status": "pending"}


@router.post("/world/events/{event_id:int}/rsvp", tags=["world"])
async def world_event_rsvp(
    event_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"world-event-rsvp:{user.id}", limit=120, window_seconds=3600)
    event = await db.scalar(
        select(WorldEvent).where(WorldEvent.id == event_id).with_for_update().limit(1)
    )
    if event is None or event.status != "active":
        raise _error(404, "Etkinlik bulunamadı.", "WORLD_EVENT_NOT_FOUND")
    if event.organizer_id == user.id:
        raise _error(422, "Kendi düzenlediğin etkinliğe katılım kaydı oluşturamazsın.", "WORLD_EVENT_OWN_RSVP")
    if await _blocked_pair(db, user.id, event.organizer_id):
        raise _error(404, "Etkinlik bulunamadı.", "WORLD_EVENT_NOT_FOUND")
    if _as_utc(event.starts_at) <= datetime.now(UTC):
        raise _error(409, "Başlamış etkinliğe yeni katılım alınmıyor.", "WORLD_EVENT_ALREADY_STARTED")
    status_value = str(payload.get("status", "")).strip().lower()
    if status_value not in {"going", "interested", "cancel"}:
        raise _error(422, "Katılım durumu geçersiz.", "INVALID_RSVP")
    attendance = await db.get(WorldEventAttendee, {"event_id": event_id, "user_id": user.id})
    if status_value == "cancel":
        if attendance is not None:
            await db.delete(attendance)
        await db.execute(delete(WorldEventReminder).where(
            WorldEventReminder.event_id == event_id,
            WorldEventReminder.user_id == user.id,
            WorldEventReminder.delivered_at.is_(None),
        ))
        await db.commit()
        return {"ok": True, "status": "none"}
    if status_value == "going" and event.capacity is not None:
        count = int(await db.scalar(
            select(func.count()).select_from(WorldEventAttendee).where(
                WorldEventAttendee.event_id == event_id,
                WorldEventAttendee.status == "going",
            )
        ) or 0)
        already_going = attendance is not None and attendance.status == "going"
        if not already_going and count >= event.capacity:
            raise _error(409, "Etkinliğin katılımcı sınırı doldu.", "WORLD_EVENT_CAPACITY_FULL")
    if attendance is None:
        attendance = WorldEventAttendee(event_id=event_id, user_id=user.id, status=status_value)
        db.add(attendance)
    else:
        attendance.status = status_value
        attendance.updated_at = datetime.now(UTC)
    if status_value == "going":
        await db.flush()
        await _schedule_event_reminders(db, event)
    else:
        await db.execute(delete(WorldEventReminder).where(
            WorldEventReminder.event_id == event_id,
            WorldEventReminder.user_id == user.id,
            WorldEventReminder.delivered_at.is_(None),
        ))
    await db.commit()
    return {"ok": True, "status": status_value}


async def _can_access_event_chat(db: AsyncSession, user_id: int, event: WorldEvent) -> bool:
    if event.organizer_id == user_id:
        return True
    if await _blocked_pair(db, user_id, event.organizer_id):
        return False
    attendee = await db.get(WorldEventAttendee, {"event_id": event.id, "user_id": user_id})
    return attendee is not None and attendee.status in {"going", "interested"}


@router.get("/world/events/{event_id:int}/chat", tags=["world"])
async def get_world_event_chat(
    event_id: int,
    before_id: int | None = Query(default=None, gt=0),
    limit: int = Query(default=50, ge=1, le=100),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    event = await db.get(WorldEvent, event_id)
    if event is None or event.status != "active" or not await _can_access_event_chat(db, user.id, event):
        raise _error(403, "Etkinlik sohbetine erişim yetkin yok.", "WORLD_EVENT_CHAT_FORBIDDEN")
    statement = (
        select(WorldEventChatMessage, User.username, User.avatar_url)
        .join(User, User.id == WorldEventChatMessage.user_id)
        .where(WorldEventChatMessage.event_id == event_id)
    )
    if before_id is not None:
        statement = statement.where(WorldEventChatMessage.id < before_id)
    rows = (await db.execute(
        statement.order_by(WorldEventChatMessage.id.desc()).limit(limit)
    )).all()
    items = []
    for row in reversed(rows):
        if await _blocked_pair(db, user.id, row[0].user_id):
            continue
        items.append({
            "id": row[0].id,
            "event_id": row[0].event_id,
            "user_id": row[0].user_id,
            "username": row.username,
            "avatar_url": row.avatar_url,
            "body": row[0].body,
            "created_at": _as_utc(row[0].created_at).isoformat() if row[0].created_at else None,
        })
    next_cursor = min((item["id"] for item in items), default=0)
    await db.execute(update(Notification).where(
        Notification.user_id == user.id,
        Notification.type == "world_event_chat",
        Notification.target_type == "world_event",
        Notification.target_id == event_id,
        Notification.is_read.is_(False),
    ).values(is_read=True))
    await db.commit()
    return {"ok": True, "items": items, "next_cursor": next_cursor}


@router.post("/world/events/{event_id:int}/chat", tags=["world"])
async def send_world_event_chat(
    event_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    await enforce_rate_limit(db, f"world-event-chat:{user.id}", limit=120, window_seconds=3600)
    event = await db.get(WorldEvent, event_id)
    if event is None or event.status != "active" or not await _can_access_event_chat(db, user.id, event):
        raise _error(403, "Etkinlik sohbetine erişim yetkin yok.", "WORLD_EVENT_CHAT_FORBIDDEN")
    body = str(payload.get("body", "")).strip()
    if not body or len(body) > 2000:
        raise _error(422, "Etkinlik mesajı 1-2000 karakter arasında olmalı.", "INVALID_WORLD_EVENT_CHAT")
    enforce_text_moderation(body, "world event chat")
    message = WorldEventChatMessage(event_id=event_id, user_id=user.id, body=body)
    db.add(message)
    await db.flush()
    recipients = set(await db.scalars(
        select(WorldEventAttendee.user_id).where(
            WorldEventAttendee.event_id == event_id,
            WorldEventAttendee.status.in_({"going", "interested"}),
        )
    ))
    recipients.add(event.organizer_id)
    recipients.discard(user.id)
    for recipient_id in recipients:
        if await _blocked_pair(db, recipient_id, user.id):
            continue
        db.add(Notification(
            user_id=recipient_id,
            type="world_event_chat",
            text=f"{user.username}: {body[:120]}",
            target_type="world_event",
            target_id=event_id,
            actor_user_id=user.id,
        ))
    await db.commit()
    return {"ok": True, "id": message.id}


@router.post("/world/events/{event_id:int}/cancel", tags=["world"])
async def cancel_world_event(
    event_id: int,
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, bool]:
    user = await _require_user(db, authorization)
    event = await db.get(WorldEvent, event_id)
    if event is None:
        raise _error(404, "Etkinlik bulunamadı.", "WORLD_EVENT_NOT_FOUND")
    if event.organizer_id != user.id and user.id not in _admins():
        raise _error(403, "Etkinliği iptal etme yetkin yok.", "WORLD_EVENT_FORBIDDEN")
    event.status = "cancelled"
    event.updated_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True}


@router.get("/admin/world-events", tags=["world-admin"])
async def admin_world_event_queue(
    status_filter: str = Query(default="pending", alias="status"),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    await _admin(authorization, db)
    if status_filter not in {"pending", "active", "rejected", "cancelled"}:
        raise _error(422, "Etkinlik durumu geçersiz.", "INVALID_WORLD_EVENT_STATUS")
    rows = (
        await db.execute(
            select(WorldEvent, User)
            .join(User, User.id == WorldEvent.organizer_id)
            .where(WorldEvent.status == status_filter)
            .order_by(WorldEvent.id.asc())
            .limit(200)
        )
    ).all()
    items = []
    for event, organizer in rows:
        going_count, interested_count = await _event_counts(db, event.id)
        items.append(_event_json(event, organizer, going_count, interested_count))
    return {"ok": True, "items": items}


@router.post("/admin/world-events/{event_id:int}/status", tags=["world-admin"])
async def moderate_world_event(
    event_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    admin = await _admin(authorization, db)
    status_value = str(payload.get("status", "")).strip().lower()
    moderation_note = str(payload.get("moderation_note", "")).strip()
    if status_value not in {"active", "rejected", "cancelled"} or len(moderation_note) > 500:
        raise _error(422, "Etkinlik moderasyon kararı geçersiz.", "INVALID_WORLD_EVENT_STATUS")
    event = await db.scalar(
        select(WorldEvent).where(WorldEvent.id == event_id).with_for_update().limit(1)
    )
    if event is None:
        raise _error(404, "Etkinlik bulunamadı.", "WORLD_EVENT_NOT_FOUND")
    if event.status != "pending":
        raise _error(409, "Yalnızca bekleyen etkinlikler değerlendirilebilir.", "WORLD_EVENT_ALREADY_REVIEWED")
    if status_value == "active" and _as_utc(event.starts_at) <= datetime.now(UTC):
        raise _error(409, "Başlamış etkinlik yayına alınamaz.", "WORLD_EVENT_ALREADY_STARTED")
    event.status = status_value
    event.moderation_note = moderation_note
    event.reviewed_by = admin.id
    event.reviewed_at = datetime.now(UTC)
    event.updated_at = datetime.now(UTC)
    if status_value == "active":
        await _schedule_event_reminders(db, event)
        db.add(Notification(
            user_id=event.organizer_id,
            type="world_event_status",
            text=f"Etkinlik önerin onaylandı ve BEN WORLD haritasında yayına alındı: {event.title}",
            target_type="world_event",
            target_id=event.id,
            actor_user_id=admin.id,
        ))
    else:
        await db.execute(delete(WorldEventReminder).where(WorldEventReminder.event_id == event.id))
    await db.commit()
    return {"ok": True, "id": event_id, "status": status_value}


@router.post("/world/events/{event_id:int}/report", tags=["world"])
@router.post("/world/events/{event_id:int}/reports", tags=["world"])
async def report_world_event(
    event_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    user = await _require_user(db, authorization)
    event = await db.get(WorldEvent, event_id)
    if event is None or event.status != "active":
        raise _error(404, "Etkinlik bulunamadı.", "WORLD_EVENT_NOT_FOUND")
    reason = str(payload.get("reason", "other")).strip()
    details = str(payload.get("details", "")).strip()
    if reason not in {"spam", "harassment", "hate", "false_information", "unsafe", "other"} or len(details) > 2000:
        raise _error(422, "Şikâyet bilgileri geçersiz.", "INVALID_REPORT")
    db.add(ContentReport(reporter_id=user.id, target_type="world_event", target_id=event_id, reason=reason, details=details))
    await db.commit()
    return {"ok": True}


@router.get("/map/featured-places", tags=["world"])
@router.get("/world/featured-places", tags=["world"])
async def featured_places(
    request: Request,
    limit: int = Query(default=60, ge=1, le=100),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    bounds = _validate_bounds(request.query_params)
    south, west, north, east = bounds
    now = datetime.now(UTC)
    longitude = FeaturedPlace.lng.between(west, east) if west <= east else or_(FeaturedPlace.lng >= west, FeaturedPlace.lng <= east)
    rows = (await db.scalars(
        select(FeaturedPlace).where(
            FeaturedPlace.status == "active",
            FeaturedPlace.starts_at <= now,
            FeaturedPlace.ends_at > now,
            FeaturedPlace.lat.between(south, north),
            longitude,
        ).order_by(FeaturedPlace.id.desc()).limit(limit)
    )).all()
    items = [{
        "id": row.id,
        "title": row.title,
        "kind": row.kind,
        "category": row.category,
        "address": row.address,
        "description": row.description,
        "lat": row.lat,
        "lng": row.lng,
        "image_url": row.image_url,
        "action_label": row.action_label,
        "action_url": row.action_url,
        "ends_at": _as_utc(row.ends_at).isoformat(),
        "is_featured_place": True,
    } for row in rows]
    return {"ok": True, "items": items}


@router.get("/world/places/search", tags=["world"])
async def search_featured_places(
    q: str,
    limit: int = 20,
    db: AsyncSession = Depends(get_db),
) -> list[dict[str, Any]]:
    query = q.strip()[:80]
    if len(query) < 2:
        return []
    limit = max(1, min(50, limit))
    rows = (await db.scalars(
        select(FeaturedPlace).where(
            FeaturedPlace.status == "active",
            or_(
                func.lower(FeaturedPlace.title).like(f"%{query.casefold()}%"),
                func.lower(FeaturedPlace.address).like(f"%{query.casefold()}%"),
                func.lower(FeaturedPlace.category).like(f"%{query.casefold()}%"),
            ),
        ).order_by(FeaturedPlace.title.asc()).limit(limit)
    )).all()
    return [
        {"id": row.id, "title": row.title, "category": row.category, "lat": row.lat, "lng": row.lng,
         "address": row.address, "image_url": row.image_url, "target_url": row.target_url}
        for row in rows
    ]


@router.get("/admin/map/featured-places", tags=["world-admin"])
async def admin_featured_places(
    limit: int = Query(default=100, ge=1, le=200),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    await _admin(authorization, db)
    rows = (await db.scalars(
        select(FeaturedPlace).order_by(FeaturedPlace.id.desc()).limit(limit)
    )).all()
    return {"ok": True, "items": [{
        "id": row.id, "title": row.title, "kind": row.kind, "category": row.category,
        "address": row.address, "description": row.description, "lat": row.lat, "lng": row.lng,
        "image_url": row.image_url, "action_label": row.action_label, "action_url": row.action_url,
        "starts_at": _as_utc(row.starts_at).isoformat(), "ends_at": _as_utc(row.ends_at).isoformat(),
        "status": row.status,
    } for row in rows]}


@router.post("/admin/map/featured-places", tags=["world-admin"])
@router.post("/admin/world/featured-places", tags=["world-admin"])
async def create_featured_place(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    admin = await _admin(authorization, db)
    title = str(payload.get("title", "")).strip()
    kind = str(payload.get("kind", "featured_place")).strip()
    category = str(payload.get("category", "")).strip()
    address = str(payload.get("address", "")).strip()
    description = str(payload.get("description", "")).strip()
    image_url = str(payload.get("image_url", "")).strip()
    action_label = str(payload.get("action_label", "")).strip()
    action_url = str(payload.get("action_url", "")).strip()
    try:
        lat, lng = float(payload["lat"]), float(payload["lng"])
    except (KeyError, TypeError, ValueError):
        raise _error(422, "Mekân koordinatları geçersiz.", "INVALID_FEATURED_PLACE") from None
    starts_at = _parse_datetime(payload.get("starts_at")) if payload.get("starts_at") else datetime.now(UTC)
    ends_at = _parse_datetime(payload.get("ends_at"))
    if (
        not title or len(title) > 120 or kind not in {"featured_place", "public_point", "event_zone", "editorial"}
        or not category or len(category) > 60 or not address or len(address) > 300
        or len(description) > 700 or len(action_label) > 48
        or not math.isfinite(lat) or not -90 <= lat <= 90
        or not math.isfinite(lng) or not -180 <= lng <= 180
        or starts_at is None or ends_at is None or ends_at <= starts_at
    ):
        raise _error(422, "Öne çıkarılmış mekân bilgileri geçersiz.", "INVALID_FEATURED_PLACE")
    _require_https_url(image_url, "Görsel")
    _require_https_url(action_url, "Aksiyon bağlantısı")
    enforce_text_moderation(title, "featured place title")
    enforce_text_moderation(description, "featured place description")
    place = FeaturedPlace(
        title=title, kind=kind, category=category, address=address, description=description,
        lat=lat, lng=lng, image_url=image_url, action_label=action_label, action_url=action_url,
        starts_at=starts_at, ends_at=ends_at, status="draft", created_by=admin.id,
    )
    db.add(place)
    await db.commit()
    return {"ok": True, "id": place.id, "status": "draft"}


@router.post("/admin/map/featured-places/{place_id:int}/status", tags=["world-admin"])
async def set_featured_place_status(
    place_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    await _admin(authorization, db)
    status_value = str(payload.get("status", "")).strip().lower()
    if status_value not in {"draft", "active", "paused", "ended"}:
        raise _error(422, "Öne çıkarılmış mekân durumu geçersiz.", "INVALID_FEATURED_PLACE_STATUS")
    place = await db.get(FeaturedPlace, place_id)
    if place is None:
        raise _error(404, "Öne çıkarılmış mekân bulunamadı.", "FEATURED_PLACE_NOT_FOUND")
    place.status = status_value
    place.updated_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True, "updated": True}


@router.get("/map/ads", tags=["world"])
async def map_ads(
    request: Request,
    limit: int = Query(default=60, ge=1, le=100),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    bounds = _validate_bounds(request.query_params)
    south, west, north, east = bounds
    now = datetime.now(UTC)
    longitude = MapAdCampaign.lng.between(west, east) if west <= east else or_(MapAdCampaign.lng >= west, MapAdCampaign.lng <= east)
    rows = (await db.scalars(
        select(MapAdCampaign).where(
            MapAdCampaign.status == "active",
            MapAdCampaign.lat.between(south, north),
            longitude,
            MapAdCampaign.starts_at <= now,
            MapAdCampaign.ends_at > now,
        ).order_by(MapAdCampaign.id.desc()).limit(limit)
    )).all()
    return {"ok": True, "items": [{
        "id": row.id,
        "business_name": row.business_name,
        "category": row.category,
        "address": row.address,
        "description": row.description,
        "lat": row.lat,
        "lng": row.lng,
        "image_url": row.image_url,
        "website_url": row.website_url,
        "is_sponsored": True,
        "sponsored_label": "Sponsorlu",
        "starts_at": _as_utc(row.starts_at).isoformat(),
        "ends_at": _as_utc(row.ends_at).isoformat(),
    } for row in rows]}


@router.get("/admin/map-ads", tags=["world-admin"])
async def admin_map_ads(
    limit: int = Query(default=100, ge=1, le=200),
    status: str = Query(default="all"),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    await _admin(authorization, db)
    if status != "all" and status not in {"draft", "active", "paused", "ended"}:
        raise _error(422, "Reklam durumu geçersiz.", "INVALID_MAP_AD_STATUS")
    statement = select(MapAdCampaign)
    if status != "all":
        statement = statement.where(MapAdCampaign.status == status)
    rows = (await db.scalars(statement.order_by(MapAdCampaign.id.desc()).limit(limit))).all()
    return {"ok": True, "items": [{
        "id": row.id, "business_name": row.business_name, "category": row.category,
        "address": row.address, "description": row.description, "lat": row.lat, "lng": row.lng,
        "image_url": row.image_url, "website_url": row.website_url,
        "starts_at": _as_utc(row.starts_at).isoformat(), "ends_at": _as_utc(row.ends_at).isoformat(),
        "status": row.status,
    } for row in rows]}


@router.post("/admin/map-ads", tags=["world-admin"])
async def create_map_ad(
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    admin = await _admin(authorization, db)
    business = str(payload.get("business_name", "")).strip()
    category = str(payload.get("category", "")).strip()
    address = str(payload.get("address", "")).strip()
    description = str(payload.get("description", "")).strip()
    image_url = str(payload.get("image_url", "")).strip()
    website_url = str(payload.get("website_url", "")).strip()
    try:
        lat, lng = float(payload["lat"]), float(payload["lng"])
    except (KeyError, TypeError, ValueError):
        raise _error(422, "Reklam koordinatları geçersiz.", "INVALID_MAP_AD") from None
    starts_at = _parse_datetime(payload.get("starts_at"))
    ends_at = _parse_datetime(payload.get("ends_at"))
    if (
        not business or len(business) > 120
        or not category or len(category) > 60
        or not address or len(address) > 300
        or not description or len(description) > 500
        or not math.isfinite(lat) or not -90 <= lat <= 90
        or not math.isfinite(lng) or not -180 <= lng <= 180
        or starts_at is None or ends_at is None or ends_at <= starts_at
    ):
        raise _error(422, "Harita reklamı bilgileri geçersiz.", "INVALID_MAP_AD")
    _require_https_url(image_url, "Görsel")
    _require_https_url(website_url, "Web sitesi")
    enforce_text_moderation(business, "map ad business")
    enforce_text_moderation(description, "map ad description")
    campaign = MapAdCampaign(
        business_name=business, category=category, address=address, description=description,
        lat=lat, lng=lng, image_url=image_url, website_url=website_url,
        starts_at=starts_at, ends_at=ends_at, status="draft", created_by=admin.id,
    )
    db.add(campaign)
    await db.commit()
    return {"ok": True, "id": campaign.id, "status": "draft"}


@router.post("/admin/map-ads/{campaign_id:int}/status", tags=["world-admin"])
async def set_map_ad_status(
    campaign_id: int,
    payload: dict[str, Any] = Body(...),
    authorization: str | None = Header(default=None),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    await _admin(authorization, db)
    status_value = str(payload.get("status", "")).strip().lower()
    if status_value not in {"draft", "active", "paused", "ended"}:
        raise _error(422, "Reklam durumu geçersiz.", "INVALID_MAP_AD_STATUS")
    campaign = await db.get(MapAdCampaign, campaign_id)
    if campaign is None:
        raise _error(404, "Reklam kampanyası bulunamadı.", "MAP_AD_NOT_FOUND")
    campaign.status = status_value
    campaign.updated_at = datetime.now(UTC)
    await db.commit()
    return {"ok": True, "updated": True}
