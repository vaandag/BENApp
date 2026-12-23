import asyncio
from datetime import UTC, datetime

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.database import get_db
from app.main import app
from app.models import Base
from app.models.connect import Notification
from app.models.memory import MemoryLike


@pytest.fixture
def client_and_factory(tmp_path):
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{tmp_path / 'legacy-notifications.sqlite3'}",
        poolclass=NullPool,
    )
    factory = async_sessionmaker(engine, expire_on_commit=False, autoflush=False)

    async def create_schema():
        async with engine.begin() as connection:
            await connection.run_sync(Base.metadata.create_all)

    asyncio.run(create_schema())

    async def override_get_db():
        async with factory() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as client:
            yield client, factory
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


def test_feed_and_legacy_list_resolve_unique_memory_like_target(client_and_factory):
    client, factory = client_and_factory
    owner_id, owner_token = _register(
        client,
        "legacy-like-owner",
        "legacy-like-owner@example.com",
    )
    actor_id, _ = _register(
        client,
        "legacy-like-actor",
        "legacy-like-actor@example.com",
    )
    created = client.post(
        "/api/memories",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={
            "title": "Legacy map memory",
            "body": "Historical notification target",
            "type": "text",
            "privacy": "public",
            "post_type": "memory",
            "client_id": "legacy-notification-memory",
            "lat": 41.01,
            "lng": 28.97,
            "location_accuracy": 10,
            "location_captured_at": datetime.now(UTC).isoformat(),
        },
    )
    assert created.status_code == 200, created.text
    memory_id = created.json()["id"]
    event_time = datetime.now(UTC)

    async def insert_legacy_rows():
        async with factory() as db:
            db.add(MemoryLike(memory_id=memory_id, user_id=actor_id, created_at=event_time))
            db.add(
                Notification(
                    user_id=owner_id,
                    type="like",
                    text="@legacy-like-actor liked your memory",
                    is_read=False,
                    target_type=None,
                    target_id=None,
                    actor_user_id=actor_id,
                    target_comment_id=None,
                    created_at=event_time,
                )
            )
            await db.commit()

    asyncio.run(insert_legacy_rows())

    headers = {"Authorization": f"Bearer {owner_token}"}
    feed = client.get("/api/notifications/feed", params={"after_id": 0}, headers=headers)
    assert feed.status_code == 200, feed.text
    assert len(feed.json()["items"]) == 1
    notification = feed.json()["items"][0]
    assert notification["target_type"] == "memory"
    assert notification["target_id"] == memory_id

    legacy_list = client.get("/api/notifications", headers=headers)
    assert legacy_list.status_code == 200, legacy_list.text
    assert legacy_list.json()[0]["target_type"] == "memory"
    assert legacy_list.json()[0]["target_id"] == memory_id
