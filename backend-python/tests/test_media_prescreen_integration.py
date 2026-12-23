import asyncio
from datetime import UTC, datetime

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.api.routes import media as media_routes
from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base
from app.models.connect import MediaAsset
from app.services.media_moderation import MediaPrescreenResult


def _png_bytes() -> bytes:
    # A minimal PNG signature plus a small body is sufficient for the service's
    # signature gate; automated moderation itself is replaced by a deterministic stub.
    return b"\x89PNG\r\n\x1a\n" + b"BEN-prescreen-test-image"


@pytest.fixture
def client(tmp_path, monkeypatch):
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{tmp_path / 'media-prescreen.sqlite3'}",
        poolclass=NullPool,
    )
    factory = async_sessionmaker(engine, expire_on_commit=False, autoflush=False)

    async def create_schema():
        async with engine.begin() as connection:
            await connection.run_sync(Base.metadata.create_all)

    asyncio.run(create_schema())
    settings = get_settings()
    media_root = tmp_path / "media-root"
    monkeypatch.setattr(settings, "media_storage_root", str(media_root))

    async def override_get_db():
        async with factory() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as test_client:
            yield test_client, factory, media_root
    finally:
        app.dependency_overrides.clear()
        asyncio.run(engine.dispose())


def _register(client: TestClient) -> tuple[int, str]:
    response = client.post("/api/auth/register", json={
        "username": "prescreen-owner",
        "email": "prescreen-owner@example.com",
        "password": "BEN-safe-password-123",
    })
    assert response.status_code == 200, response.text
    body = response.json()
    return body["user"]["id"], body["token"]


def test_upload_persists_advisory_prescreen_but_stays_pending(client, monkeypatch):
    client, factory, media_root = client
    owner_id, token = _register(client)
    settings = get_settings()
    monkeypatch.setattr(settings, "admin_user_ids", str(owner_id))
    headers = {
        "Authorization": f"Bearer {token}",
        "X-Upload-Id": "prescreen-route-upload-001",
    }
    checked_at = datetime.now(UTC)

    async def flagged_prescreen(path, mime_type):
        assert path.parent.name == ".quarantine"
        assert mime_type == "image/png"
        return MediaPrescreenResult(
            provider="test:moderation",
            flagged=True,
            categories={"violence": True},
            checked_at=checked_at,
            error_code="",
        )

    monkeypatch.setattr(media_routes, "prescreen_media", flagged_prescreen)
    response = client.post(
        "/api/uploads/media",
        headers=headers,
        files={"media": ("test.png", _png_bytes(), "image/png")},
    )
    assert response.status_code == 422, response.text
    assert response.json()["code"] == "MEDIA_REVIEW_REQUIRED"
    quarantined = list((media_root / ".quarantine").glob("*.png"))
    assert len(quarantined) == 1
    filename = quarantined[0].name

    async def verify_asset():
        async with factory() as db:
            asset = await db.scalar(
                select(MediaAsset).where(MediaAsset.stored_name == filename)
            )
            assert asset is not None
            assert asset.status == "pending"
            assert asset.moderation_provider == "test:moderation"
            assert asset.moderation_flagged is True
            assert asset.moderation_categories == {"violence": True}
            assert asset.moderation_checked_at is not None
            assert asset.moderation_error == ""

    asyncio.run(verify_asset())
    assert (media_root / ".quarantine" / filename).is_file()
    assert not (media_root / filename).exists()
    queue = client.get("/api/admin/media-moderation", headers=headers)
    assert queue.status_code == 200, queue.text
    entry = next(row for row in queue.json() if row["filename"] == filename)
    assert entry["provider"] == "test:moderation"
    assert entry["categories"] == ["violence"]
    assert entry["categories"] == ["violence"]
    # A flagged result is recorded for the moderator but cannot change pending
    # status or make the private quarantine path publicly downloadable.
    assert entry["status"] == "review"
