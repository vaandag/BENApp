import asyncio

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base
from app.models.connect import AdminAnnouncement, Notification


@pytest.fixture
def client(tmp_path, monkeypatch):
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{tmp_path / 'admin-announcements.sqlite3'}",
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
    assert response.status_code == 200
    return response.json()["user"]["id"], response.json()["token"]


def test_admin_announcement_authorization_broadcast_target_and_history(client):
    client, factory, settings = client
    admin_id, admin_token = _register(client, "announcement-admin", "announcement-admin@example.com")
    target_id, target_token = _register(client, "announcement-target", "announcement-target@example.com")
    other_id, other_token = _register(client, "announcement-other", "announcement-other@example.com")
    admin = {"Authorization": f"Bearer {admin_token}"}
    target = {"Authorization": f"Bearer {target_token}"}

    forbidden = client.get("/api/admin/notifications", headers=target)
    assert forbidden.status_code == 403
    assert forbidden.json()["code"] == "ADMIN_REQUIRED"

    settings.admin_user_ids = str(admin_id)
    search = client.get("/api/admin/users", headers=admin, params={"q": "announcement-tar"})
    assert search.status_code == 200
    assert search.json()[0]["id"] == target_id

    broadcast = client.post("/api/admin/notifications", headers=admin, json={
        "audience": "all",
        "title": "BEN güncellemesi",
        "body": "Yeni özellikler kullanıma açıldı.",
    })
    assert broadcast.status_code == 200, broadcast.text
    assert broadcast.json()["sent"] is True
    assert broadcast.json()["recipient_count"] == 3

    targeted = client.post("/api/admin/notifications", headers=admin, json={
        "audience": "user",
        "user_id": target_id,
        "title": "Hesabına özel",
        "body": "Sana özel bir duyuru.",
    })
    assert targeted.status_code == 200, targeted.text
    assert targeted.json()["recipient_count"] == 1

    history = client.get("/api/admin/notifications", headers=admin)
    assert history.status_code == 200
    assert len(history.json()) == 2
    assert history.json()[0]["audience"] == "user"
    assert history.json()[0]["target_username"] == "announcement-target"

    async def verify_notifications():
        async with factory() as session:
            target_count = int(await session.scalar(
                select(func.count()).select_from(Notification).where(Notification.user_id == target_id)
            ) or 0)
            other_count = int(await session.scalar(
                select(func.count()).select_from(Notification).where(Notification.user_id == other_id)
            ) or 0)
            announcement_count = int(await session.scalar(
                select(func.count()).select_from(AdminAnnouncement)
            ) or 0)
            targeted_notification = await session.scalar(
                select(Notification)
                .where(
                    Notification.user_id == target_id,
                    Notification.type == "announcement",
                )
                .order_by(Notification.id.desc())
            )
            assert target_count == 2
            assert other_count == 1
            assert announcement_count == 2
            assert targeted_notification is not None
            assert targeted_notification.text == "Hesabına özel\\nSana özel bir duyuru."

    asyncio.run(verify_notifications())
