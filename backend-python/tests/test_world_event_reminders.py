import asyncio
from datetime import UTC, datetime, timedelta

import pytest
from cryptography.fernet import Fernet
from fastapi.testclient import TestClient
from sqlalchemy import func, select, update
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base
from app.models.connect import Notification, NotificationDevice, NotificationPushDelivery
from app.models.world import WorldEventReminder
from app.services import push_dispatch
from app.services.push_notifications import encrypt_push_token, push_token_digest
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
    monkeypatch.setattr(settings, "push_token_encryption_key", Fernet.generate_key().decode())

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


def test_due_event_reminder_is_delivered_once_and_marked(client, monkeypatch):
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
    raw_push_token = "fcm:world-event-reminder-device-token"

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
            db.add(NotificationDevice(
                user_id=attendee_id,
                device_id="ben-world-reminder-device-0001",
                platform="android",
                label="Reminder test device",
                push_provider="fcm",
                push_token_type="fcm_token",
                push_token_hash=push_token_digest(raw_push_token),
                push_token_encrypted=encrypt_push_token(raw_push_token),
                enabled=True,
            ))
            await db.commit()

    asyncio.run(make_reminder_due())

    async def dispatch():
        async with factory() as db:
            return await dispatch_due_world_event_reminders(db, limit=50, now=datetime.now(UTC))

    first = asyncio.run(dispatch())
    second = asyncio.run(dispatch())
    assert first == {"scanned": 1, "delivered": 1, "skipped": 0}
    assert second == {"scanned": 0, "delivered": 0, "skipped": 0}

    sent: list[tuple[str, str, int]] = []

    async def fake_send(provider, token_value, notification, **_kwargs):
        sent.append((provider, token_value, notification.id))
        assert notification.type == "world_event_reminder"
        return "projects/ben-test/messages/world-event-reminder"

    monkeypatch.setattr(push_dispatch, "send_push_notification", fake_send)

    async def dispatch_push():
        async with factory() as db:
            return await push_dispatch.dispatch_pending_push_notifications(db, limit=20)

    push_result = asyncio.run(dispatch_push())
    assert push_result == {
        "queued": 1,
        "processed": 1,
        "accepted": 1,
        "failed": 0,
        "skipped": 0,
        "deferred": 0,
    }
    assert len(sent) == 1
    assert sent[0][0] == "fcm"
    assert sent[0][1] == raw_push_token

    async def verify_delivery():
        async with factory() as db:
            notification = await db.scalar(
                select(Notification).where(
                    Notification.user_id == attendee_id,
                    Notification.type == "world_event_reminder",
                    Notification.target_id == event_id,
                )
            )
            reminder = await db.scalar(select(WorldEventReminder).where(
                WorldEventReminder.event_id == event_id,
                WorldEventReminder.user_id == attendee_id,
                WorldEventReminder.reminder_type == "24h",
            ))
            assert notification is not None
            delivery = await db.scalar(
                select(NotificationPushDelivery).where(
                    NotificationPushDelivery.notification_id == notification.id
                )
            )
            assert reminder is not None and reminder.delivered_at is not None
            assert delivery is not None
            assert delivery.status == "accepted"
            assert delivery.provider_message_id == "projects/ben-test/messages/world-event-reminder"

    asyncio.run(verify_delivery())
