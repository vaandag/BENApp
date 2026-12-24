import asyncio
from datetime import UTC, datetime, timedelta

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base
from app.models.connect import LiveRoom
from app.models.social import ContentReport
from app.models.world import WorldEvent, WorldEventChatMessage


@pytest.fixture
def trust_api(tmp_path, monkeypatch):
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{tmp_path / 'trust-admin.sqlite3'}",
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
        with TestClient(app) as client:
            yield client, factory, settings
    finally:
        app.dependency_overrides.clear()
        asyncio.run(engine.dispose())


def _register(client: TestClient, username: str, email: str) -> tuple[int, str]:
    response = client.post(
        "/api/auth/register",
        json={
            "username": username,
            "email": email,
            "password": "BEN-safe-password-123",
        },
    )
    assert response.status_code == 200, response.text
    body = response.json()
    return body["user"]["id"], body["token"]


async def _create_report_targets(factory, owner_id: int):
    now = datetime.now(UTC)
    async with factory() as db:
        live = LiveRoom(
            user_id=owner_id,
            title="Reported live room",
            place="Istanbul",
            status="live",
        )
        event = WorldEvent(
            organizer_id=owner_id,
            title="Reported BEN WORLD event",
            description="Test event",
            category="community",
            location_name="Istanbul",
            latitude=41.01,
            longitude=28.97,
            starts_at=now + timedelta(hours=1),
            ends_at=now + timedelta(hours=2),
            status="active",
        )
        db.add_all([live, event])
        await db.flush()
        chat = WorldEventChatMessage(
            event_id=event.id,
            user_id=owner_id,
            body="Reported event chat message",
        )
        db.add(chat)
        await db.flush()
        target_ids = {
            "live": live.id,
            "world_event": event.id,
            "world_event_chat_message": chat.id,
        }
        await db.commit()
        return target_ids


def test_admin_status_report_queue_and_resolution_match_flutter_contract(trust_api):
    client, factory, settings = trust_api
    admin_id, admin_token = _register(
        client,
        "trust-admin",
        "trust-admin@example.com",
    )
    reporter_id, reporter_token = _register(
        client,
        "trust-reporter",
        "trust-reporter@example.com",
    )
    owner_id, _ = _register(
        client,
        "trust-content-owner",
        "trust-owner@example.com",
    )
    settings.admin_user_ids = str(admin_id)
    targets = asyncio.run(_create_report_targets(factory, owner_id))

    async def add_reports():
        async with factory() as db:
            user_report = ContentReport(
                reporter_id=reporter_id,
                target_type="user",
                target_id=owner_id,
                reason="harassment",
                details="User report details",
            )
            chat_report = ContentReport(
                reporter_id=reporter_id,
                target_type="world_event_chat_message",
                target_id=targets["world_event_chat_message"],
                reason="spam",
                details="Event chat report details",
            )
            db.add_all([user_report, chat_report])
            await db.flush()
            ids = (user_report.id, chat_report.id)
            await db.commit()
            return ids

    user_report_id, chat_report_id = asyncio.run(add_reports())
    admin = {"Authorization": f"Bearer {admin_token}"}
    reporter = {"Authorization": f"Bearer {reporter_token}"}

    status = client.get("/api/admin/status", headers=admin)
    assert status.status_code == 200
    assert status.json() == {"is_admin": True}

    non_admin_status = client.get("/api/admin/status", headers=reporter)
    assert non_admin_status.status_code == 200
    assert non_admin_status.json() == {"is_admin": False}

    forbidden = client.get("/api/admin/reports", headers=reporter)
    assert forbidden.status_code == 403
    assert forbidden.json()["code"] == "ADMIN_REQUIRED"

    queue = client.get(
        "/api/admin/reports",
        params={"status": "open"},
        headers=admin,
    )
    assert queue.status_code == 200, queue.text
    assert isinstance(queue.json(), list)
    reports = {item["id"]: item for item in queue.json()}
    assert reports[user_report_id]["reporter_username"] == "trust-reporter"
    assert reports[user_report_id]["target_preview"] == "@trust-content-owner"
    assert reports[user_report_id]["target_author_username"] == "trust-content-owner"

    chat = reports[chat_report_id]
    assert chat["target_preview"] == "Reported event chat message"
    assert chat["target_author_username"] == "trust-content-owner"
    assert chat["target_event_title"] == "Reported BEN WORLD event"

    resolved = client.post(
        f"/api/admin/reports/{chat_report_id}/resolve",
        headers=admin,
        json={"status": "resolved"},
    )
    assert resolved.status_code == 200, resolved.text
    assert resolved.json()["ok"] is True

    resolved_queue = client.get(
        "/api/admin/reports",
        params={"status": "resolved"},
        headers=admin,
    )
    assert resolved_queue.status_code == 200
    assert [item["id"] for item in resolved_queue.json()] == [chat_report_id]
    assert resolved_queue.json()[0]["reviewed_by"] == admin_id
    assert resolved_queue.json()[0]["reviewed_at"]


def test_report_creation_supports_live_event_and_event_chat_targets(trust_api):
    client, factory, _settings = trust_api
    owner_id, _ = _register(
        client,
        "trust-target-owner",
        "trust-target-owner@example.com",
    )
    _reporter_id, reporter_token = _register(
        client,
        "trust-target-reporter",
        "trust-target-reporter@example.com",
    )
    targets = asyncio.run(_create_report_targets(factory, owner_id))
    headers = {"Authorization": f"Bearer {reporter_token}"}

    for target_type, target_id in targets.items():
        response = client.post(
            "/api/reports",
            headers=headers,
            json={
                "target_type": target_type,
                "target_id": target_id,
                "reason": "spam",
                "details": f"Report for {target_type}",
            },
        )
        assert response.status_code == 200, response.text
        assert response.json()["report_id"] > 0


def test_own_world_event_and_event_chat_cannot_be_reported(trust_api):
    client, factory, _settings = trust_api
    owner_id, owner_token = _register(
        client,
        "trust-self-owner",
        "trust-self-owner@example.com",
    )
    targets = asyncio.run(_create_report_targets(factory, owner_id))
    headers = {"Authorization": f"Bearer {owner_token}"}

    for target_type in ("world_event", "world_event_chat_message"):
        response = client.post(
            "/api/reports",
            headers=headers,
            json={
                "target_type": target_type,
                "target_id": targets[target_type],
                "reason": "spam",
                "details": "Own item",
            },
        )
        assert response.status_code == 422
        assert response.json()["code"] == "REPORT_OWN_CONTENT"
