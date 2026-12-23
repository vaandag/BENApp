from datetime import UTC, datetime
from typing import Any

from sqlalchemy import and_, or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.connect import Notification
from app.models.identity import User
from app.models.social import UserBlock
from app.models.world import WorldEvent, WorldEventAttendee, WorldEventReminder


async def _blocked_pair(db: AsyncSession, first_id: int, second_id: int) -> bool:
    if first_id <= 0 or second_id <= 0 or first_id == second_id:
        return False
    return bool(await db.scalar(
        select(UserBlock.blocker_id).where(or_(
            and_(UserBlock.blocker_id == first_id, UserBlock.blocked_id == second_id),
            and_(UserBlock.blocker_id == second_id, UserBlock.blocked_id == first_id),
        )).limit(1)
    ))


async def dispatch_due_world_event_reminders(
    db: AsyncSession,
    *,
    limit: int = 200,
    now: datetime | None = None,
) -> dict[str, int]:
    """Deliver due in-app reminders exactly once across concurrent workers.

    PostgreSQL row locks with SKIP LOCKED allow multiple scheduled workers.
    The reminder delivery marker and in-app notification are committed in the
    same transaction, so a retry cannot double-send after a successful commit.
    """
    if not 1 <= limit <= 1000:
        raise ValueError("Reminder batch limit must be 1-1000.")
    instant = now or datetime.now(UTC)
    if instant.tzinfo is None:
        instant = instant.replace(tzinfo=UTC)
    instant = instant.astimezone(UTC)

    due = (await db.scalars(
        select(WorldEventReminder)
        .where(
            WorldEventReminder.delivered_at.is_(None),
            WorldEventReminder.due_at <= instant,
        )
        .order_by(WorldEventReminder.due_at.asc(), WorldEventReminder.id.asc())
        .limit(limit)
        .with_for_update(skip_locked=True)
    )).all()

    delivered = 0
    skipped = 0
    for reminder in due:
        event = await db.get(WorldEvent, reminder.event_id)
        attendee = await db.get(
            WorldEventAttendee,
            {"event_id": reminder.event_id, "user_id": reminder.user_id},
        )
        if (
            event is None
            or event.status != "active"
            or attendee is None
            or attendee.status != "going"
            or event.organizer_id == reminder.user_id
        ):
            reminder.delivered_at = instant
            skipped += 1
            continue

        if await _blocked_pair(db, reminder.user_id, event.organizer_id):
            reminder.delivered_at = instant
            skipped += 1
            continue

        label = "24 saat" if reminder.reminder_type == "24h" else "1 saat"
        organizer = await db.get(User, event.organizer_id)
        event_title = event.title
        db.add(Notification(
            user_id=reminder.user_id,
            type="world_event_reminder",
            text=f"{label} sonra katılacağın etkinlik başlıyor: {event_title}",
            target_type="world_event",
            target_id=event.id,
            actor_user_id=organizer.id if organizer else None,
        ))
        reminder.delivered_at = instant
        delivered += 1

    if due:
        await db.commit()
    else:
        await db.rollback()
    return {"scanned": len(due), "delivered": delivered, "skipped": skipped}
