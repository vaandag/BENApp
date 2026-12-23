import asyncio
from datetime import UTC, datetime, timedelta

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select, update
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base
from app.models.connect import Notification
from app.models.world import WorldEventReminder
from app.services.world_event_reminders import dispatch_due_world_event_reminders


@pytest.fixture
def client(tmp_path, monkeypatch):
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{tmp_path / 'world-reminders.sqlite3'}",
        poolclass=NullPool,
    )
    factory = async_sessionmaker(engine, expire_on_commit=False, autoflush=False)

    async def create_schema():
        async with engine.begin() as connection:
            await connection.run_sync(Base.metadata.create_all)

    asyncio.run(create_schema())
    settings = get_settings()
    monkeypatch.setattr(settings, "admin_user_ids", "")

    async def override_get_db():
        async with factory() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as test_client:
            yield test_client, factory, settings
    finally:
        app.dependency_overrides.clear()
        asyncio.run(engine.dispose())


def _register(client: TestClient, username: str, email: str) -> tuple[int, str]:
    response = client.post("/api/auth/register", json={
        "username": username,
        "email": email,
        "password": "BEN-safe-password-123",
    })
    assert response.status_code == 200, response.text
    body = response.json()
    return body["user"]["id"], body["token"]


def test_due_event_reminder_is_delivered_once_and_marked(client):
    client, factory, settings = client
    organizer_id, organizer_token = _register(client, "reminder-organizer", "reminder-organizer@example.com")
    attendee_id, attendee_token = _register(client, "reminder-attendee", "reminder-attendee@example.com")
    organizer = {"Authorization": f"Bearer {organizer_token}"}
    attendee = {"Authorization": f"Bearer {attendee_token}"}
    settings.admin_user_ids = str(organizer_id)

    now = datetime.now(UTC)
    proposal = client.post("/api/world/events", headers=organizer, json={
        "title": "World reminder test",
        "description": "Reminder delivery",
        "category": "community",
        "location_name": "Istanbul",
        "latitude": 41.01,
        "longitude": 28.97,
        "starts_at": (now + timedelta(hours=26)).isoformat(),
        "ends_at": (now + timedelta(hours=27)).isoformat(),
    })
    assert proposal.status_code == 201, proposal.text
    event_id = proposal.json()["id"]

    approved = client.post(
        f"/api/admin/world-events/{event_id}/status",
        headers=organizer,
        json={"status": "active", "moderation_note": ""},
    )
    assert approved.status_code == 200, approved.text

    rsvp = client.post(
        f"/api/world/events/{event_id}/rsvp",
        headers=attendee,
        json={"status": "going"},
    )
    assert rsvp.status_code == 200, rsvp.text

    due_at = datetime.now(UTC) - timedelta(minutes=1)

    async def make_reminder_due():
        async with factory() as db:
            result = await db.execute(
                update(WorldEventReminder)
                .where(
                    WorldEventReminder.event_id == event_id,
                    WorldEventReminder.user_id == attendee_id,
                    WorldEventReminder.reminder_type == "24h",
                )
                .values(due_at=due_at)
            )
            assert result.rowcount == 1
            await db.commit()

    asyncio.run(make_reminder_due())

    async def dispatch():
        async with factory() as db:
            return await dispatch_due_world_event_reminders(db, limit=50, now=datetime.now(UTC))

    first = asyncio.run(dispatch())
    second = asyncio.run(dispatch())
    assert first == {"scanned": 1, "delivered": 1, "skipped": 0}
    assert second == {"scanned": 0, "delivered": 0, "skipped": 0}

    async def verify_delivery():
        async with factory() as db:
            count = int(await db.scalar(
                select(func.count()).select_from(Notification).where(
                    Notification.user_id == attendee_id,
                    Notification.type == "world_event_reminder",
                    Notification.target_id == event_id,
                )
            ) or 0)
            reminder = await db.scalar(select(WorldEventReminder).where(
                WorldEventReminder.event_id == event_id,
                WorldEventReminder.user_id == attendee_id,
                WorldEventReminder.reminder_type == "24h",
            ))
            assert count == 1
            assert reminder is not None and reminder.delivered_at is not None

    asyncio.run(verify_delivery())
