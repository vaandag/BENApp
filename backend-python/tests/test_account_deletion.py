import asyncio
from datetime import UTC, datetime, timedelta

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.api.routes import account as account_routes
from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base


@pytest.fixture
def client(tmp_path, monkeypatch):
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{tmp_path / 'account-deletion.sqlite3'}",
        poolclass=NullPool,
    )
    factory = async_sessionmaker(engine, expire_on_commit=False, autoflush=False)

    async def create_schema():
        async with engine.begin() as connection:
            await connection.run_sync(Base.metadata.create_all)

    asyncio.run(create_schema())
    settings = get_settings()
    media_root = tmp_path / "private-media"
    monkeypatch.setattr(settings, "media_storage_root", str(media_root))

    async def override_get_db():
        async with factory() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as test_client:
            yield test_client, media_root, factory, settings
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
    return response.json()["user"]["id"], response.json()["token"]


def test_password_confirmed_account_delete_removes_owned_media_only(client):
    client, media_root, factory, _ = client
    owner_id, owner_token = _register(client, "delete-owner", "delete-owner@example.com")
    other_id, other_token = _register(client, "delete-other", "delete-other@example.com")
    owner_headers = {"Authorization": f"Bearer {owner_token}"}
    other_headers = {"Authorization": f"Bearer {other_token}"}

    clan = client.post("/api/clans", headers=owner_headers, json={
        "name": "Silinecek klan",
        "description": "Hesap kapatma testi",
        "category": "Genel",
        "join_policy": "open",
    })
    assert clan.status_code == 201, clan.text
    clan_id = clan.json()["clan"]["id"]
    joined = client.post(f"/api/clans/{clan_id}/join", headers=other_headers)
    assert joined.status_code == 200
    event_now = datetime.now(UTC)
    clan_event = client.post(f"/api/clans/{clan_id}/events", headers=owner_headers, json={
        "title": "Silinecek klan buluşması",
        "description": "",
        "location_name": "İstanbul",
        "latitude": 41.01,
        "longitude": 28.97,
        "starts_at": (event_now + timedelta(hours=2)).isoformat(),
        "ends_at": (event_now + timedelta(hours=3)).isoformat(),
    })
    assert clan_event.status_code == 201, clan_event.text
    clan_mission = client.post(f"/api/clans/{clan_id}/missions", headers=owner_headers, json={
        "title": "Silinecek ortak görev",
        "description": "",
        "target_count": 2,
        "ends_at": (event_now + timedelta(days=3)).isoformat(),
    })
    assert clan_mission.status_code == 201, clan_mission.text
    clan_message = client.post(f"/api/clans/{clan_id}/messages", headers=other_headers,
                               json={"body": "Klanda kalacak gibi görünen mesaj"})
    assert clan_message.status_code == 200

    uploaded = client.post(
        "/api/uploads/media",
        headers={**owner_headers, "X-Upload-Id": "delete-account-media-0001"},
        files={"media": ("avatar.png", b"\x89PNG\r\n\x1a\nprivate-avatar-bytes", "image/png")},
    )
    assert uploaded.status_code == 422, uploaded.text
    assert uploaded.json()["code"] == "MEDIA_REVIEW_REQUIRED"
    queued_files = list((media_root / ".quarantine").glob("*.png"))
    assert len(queued_files) == 1
    stored_name = queued_files[0].name
    owned_file = media_root / ".quarantine" / stored_name
    assert owned_file.is_file()

    wrong_password = client.post(
        "/api/account/delete",
        headers=owner_headers,
        json={"password": "not-the-password"},
    )
    assert wrong_password.status_code == 403
    assert wrong_password.json()["code"] == "PASSWORD_CONFIRMATION_FAILED"
    assert client.get("/api/auth/me", headers=owner_headers).status_code == 200

    deleted = client.post(
        "/api/account/delete",
        headers=owner_headers,
        json={"password": "BEN-safe-password-123"},
    )
    assert deleted.status_code == 200, deleted.text
    assert deleted.json() == {"ok": True, "deleted": True}
    assert client.get("/api/auth/me", headers=owner_headers).status_code == 401
    assert not owned_file.exists()
    assert client.get("/api/auth/me", headers=other_headers).status_code == 200

    async def verify_rows():
        from app.models.identity import User
        from app.models.connect import MediaAsset
        async with factory() as db:
            assert await db.get(User, owner_id) is None
            assert await db.get(User, other_id) is not None
            assert await db.scalar(
                select(MediaAsset.id).where(MediaAsset.owner_id == owner_id)
            ) is None
            from app.models.clans import Clan, ClanMember, ClanMessage, ClanEvent, ClanEventAttendee, ClanMission, ClanMissionContribution
            for model in (Clan, ClanMember, ClanMessage, ClanEvent, ClanEventAttendee, ClanMission, ClanMissionContribution):
                assert int(await db.scalar(select(func.count()).select_from(model)) or 0) == 0

    asyncio.run(verify_rows())


def test_email_verified_account_deletion_is_generic_single_use_and_scoped(client, monkeypatch):
    client, _, _, settings = client
    _, owner_token = _register(client, "external-delete", "external-delete@example.com")
    _, other_token = _register(client, "external-keep", "external-keep@example.com")
    monkeypatch.setattr(settings, "resend_api_key", "re_test_key")
    monkeypatch.setattr(settings, "mail_from", "BEN <no-reply@example.com>")

    sent = {}

    async def capture_email(email: str, code: str, username: str):
        sent[email] = (code, username)

    monkeypatch.setattr(account_routes, "_send_account_deletion_email", capture_email)

    unknown = client.post("/api/account/deletion/request", json={"email": "unknown@example.com"})
    assert unknown.status_code == 200, unknown.text
    assert unknown.json() == {"ok": True, "accepted": True}
    assert "unknown@example.com" not in sent

    requested = client.post("/api/account/deletion/request", json={"email": " EXTERNAL-DELETE@example.com "})
    assert requested.status_code == 200, requested.text
    assert requested.json() == {"ok": True, "accepted": True}
    code, username = sent["external-delete@example.com"]
    assert len(code) == 8 and code.isdigit()
    assert username == "external-delete"

    invalid = client.post("/api/account/deletion/confirm", json={
        "email": "external-delete@example.com",
        "code": "00000000" if code != "00000000" else "11111111",
    })
    assert invalid.status_code == 422
    assert invalid.json()["code"] == "INVALID_ACCOUNT_DELETION_CODE"

    confirmed = client.post("/api/account/deletion/confirm", json={
        "email": "external-delete@example.com",
        "code": code,
    })
    assert confirmed.status_code == 200, confirmed.text
    assert confirmed.json() == {"ok": True, "deleted": True}
    assert client.get("/api/auth/me", headers={"Authorization": f"Bearer {owner_token}"}).status_code == 401
    assert client.get("/api/auth/me", headers={"Authorization": f"Bearer {other_token}"}).status_code == 200

    reused = client.post("/api/account/deletion/confirm", json={
        "email": "external-delete@example.com",
        "code": code,
    })
    assert reused.status_code == 422
    assert reused.json()["code"] == "INVALID_ACCOUNT_DELETION_CODE"
