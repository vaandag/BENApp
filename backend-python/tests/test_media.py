import asyncio
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base


@pytest.fixture
def client(tmp_path, monkeypatch):
    database_file = tmp_path / "media-test.sqlite3"
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{database_file}",
        poolclass=NullPool,
    )
    factory = async_sessionmaker(engine, expire_on_commit=False, autoflush=False)

    async def create_schema() -> None:
        async with engine.begin() as connection:
            await connection.run_sync(Base.metadata.create_all)

    asyncio.run(create_schema())
    settings = get_settings()
    monkeypatch.setattr(settings, "media_storage_root", str(tmp_path / "private-media"))
    monkeypatch.setattr(settings, "admin_user_ids", "")

    async def override_get_db():
        async with factory() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as test_client:
            yield test_client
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
    assert response.status_code == 200
    body = response.json()
    return body["user"]["id"], body["token"]


def _png_bytes() -> bytes:
    return b"\x89PNG\r\n\x1a\n" + b"BEN-TEST-PNG-CONTENT"


def test_upload_is_quarantined_private_idempotent_and_range_downloadable(client: TestClient) -> None:
    owner_id, owner_token = _register(client, "media-owner", "media-owner@example.com")
    _, other_token = _register(client, "media-other", "media-other@example.com")
    headers = {
        "Authorization": f"Bearer {owner_token}",
        "X-Upload-Id": "client-media-upload-001",
    }
    upload = client.post(
        "/api/uploads/media",
        headers=headers,
        files={"media": ("photo.png", _png_bytes(), "image/png")},
    )
    assert upload.status_code == 200
    payload = upload.json()
    assert payload["status"] == "pending"
    assert payload["moderation_required"] is True
    filename = payload["filename"]
    assert payload["url"] == f"/api/media/{filename}"
    assert payload["media_url"] == f"/api/media/{filename}"
    media_root = Path(get_settings().media_storage_root)
    quarantine_file = media_root / ".quarantine" / filename
    public_file = media_root / filename
    assert quarantine_file.is_file()
    assert not public_file.exists()

    retry = client.post(
        "/api/uploads/media",
        headers=headers,
        files={"media": ("photo.png", _png_bytes(), "image/png")},
    )
    assert retry.status_code == 200
    assert retry.json()["filename"] == filename
    assert retry.json()["deduplicated"] is True

    hidden = client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {other_token}"},
    )
    assert hidden.status_code == 404

    owner_read = client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {owner_token}", "Range": "bytes=0-7"},
    )
    assert owner_read.status_code == 206
    assert owner_read.content == b"\x89PNG\r\n\x1a\n"
    assert owner_read.headers["content-range"].startswith("bytes 0-7/")
    assert quarantine_file.is_file()
    assert not public_file.exists()


def test_avatar_rejects_video_before_saving_and_media_needs_admin_approval(client: TestClient, monkeypatch) -> None:
    owner_id, owner_token = _register(client, "media-admin-owner", "media-admin-owner@example.com")
    _, viewer_token = _register(client, "media-viewer", "media-viewer@example.com")
    owner_headers = {"Authorization": f"Bearer {owner_token}", "X-Upload-Id": "avatar-video-001"}

    video = client.post(
        "/api/uploads/avatar",
        headers=owner_headers,
        files={"avatar": ("clip.mp4", b"\x00\x00\x00\x18ftypisomrest", "video/mp4")},
    )
    assert video.status_code == 415
    assert video.json()["code"] == "AVATAR_IMAGE_REQUIRED"

    upload = client.post(
        "/api/uploads/media",
        headers={"Authorization": f"Bearer {owner_token}", "X-Upload-Id": "moderate-image-001"},
        files={"media": ("image.png", _png_bytes(), "image/png")},
    )
    assert upload.status_code == 200
    filename = upload.json()["filename"]

    settings = get_settings()
    monkeypatch.setattr(settings, "admin_user_ids", str(owner_id))
    queue = client.get(
        "/api/admin/media-moderation",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert queue.status_code == 200
    matching = next(item for item in queue.json() if item["filename"] == filename)
    admin_preview = client.get(
        f"/api/admin/media-moderation/{filename}/preview",
        headers={"Authorization": f"Bearer {owner_token}", "Range": "bytes=0-7"},
    )
    assert admin_preview.status_code == 206
    assert admin_preview.content == b"\x89PNG\r\n\x1a\n"
    assert admin_preview.headers["cache-control"] == "private, no-store"

    media_root = Path(settings.media_storage_root)
    quarantine_file = media_root / ".quarantine" / filename
    public_file = media_root / filename
    assert quarantine_file.is_file()
    assert not public_file.exists()

    assert matching["status"] == "review"
    assert matching["user_id"] == owner_id
    assert matching["mime"] == "image/png"
    assert matching["provider"]
    assert isinstance(matching["categories"], list)
    approve = client.post(
        f"/api/admin/media-moderation/{filename}/resolve",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={"status": "approved"},
    )
    assert approve.status_code == 200
    assert approve.json()["filename"] == filename
    assert approve.json()["status"] == "approved"
    public_read = client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert public_read.status_code == 200
    assert public_file.is_file()
    assert not quarantine_file.exists()


def test_rejected_media_is_removed_from_quarantine_and_never_public(client: TestClient, monkeypatch) -> None:
    owner_id, owner_token = _register(client, "media-reject-owner", "media-reject-owner@example.com")
    _, viewer_token = _register(client, "media-reject-viewer", "media-reject-viewer@example.com")
    upload = client.post(
        "/api/uploads/media",
        headers={
            "Authorization": f"Bearer {owner_token}",
            "X-Upload-Id": "media-reject-unique-001",
        },
        files={"media": ("reject.png", _png_bytes(), "image/png")},
    )
    assert upload.status_code == 200
    filename = upload.json()["filename"]
    settings = get_settings()
    monkeypatch.setattr(settings, "admin_user_ids", str(owner_id))
    queue = client.get(
        "/api/admin/media-moderation",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    entry = next(row for row in queue.json() if row["filename"] == filename)
    assert entry["status"] == "review"
    rejected = client.post(
        f"/api/admin/media-moderation/{filename}/resolve",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={"status": "rejected"},
    )
    assert rejected.status_code == 200
    assert rejected.json()["filename"] == filename

    media_root = Path(settings.media_storage_root)
    assert not (media_root / ".quarantine" / filename).exists()
    assert not (media_root / filename).exists()
    assert client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {viewer_token}"},
    ).status_code == 404
