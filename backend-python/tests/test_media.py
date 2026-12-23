import asyncio
from datetime import UTC, datetime
from pathlib import Path

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.api.routes import media as media_routes
from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base
from app.services.media_moderation import MediaPrescreenResult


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


async def _safe_prescreen(path, mime_type):
    assert path.is_file()
    assert mime_type == "image/png"
    return MediaPrescreenResult(
        provider="test:moderation",
        flagged=False,
        categories={},
        checked_at=datetime.now(UTC),
        error_code="",
    )


async def _review_prescreen(path, mime_type):
    assert path.is_file()
    assert mime_type == "image/png"
    return MediaPrescreenResult(
        provider="test:moderation",
        flagged=True,
        categories={"violence": True},
        checked_at=datetime.now(UTC),
        error_code="",
    )


async def _reject_prescreen(path, mime_type):
    assert path.is_file()
    assert mime_type == "image/png"
    return MediaPrescreenResult(
        provider="test:moderation",
        flagged=True,
        categories={"sexual": True},
        checked_at=datetime.now(UTC),
        error_code="",
    )


def test_approved_media_upload_matches_flutter_contract_and_is_idempotent(
    client: TestClient,
    monkeypatch,
) -> None:
    owner_id, owner_token = _register(client, "media-owner", "media-owner@example.com")
    _, other_token = _register(client, "media-other", "media-other@example.com")
    monkeypatch.setattr(media_routes, "prescreen_media", _safe_prescreen)
    headers = {
        "Authorization": f"Bearer {owner_token}",
        "X-Upload-Id": "client-media-upload-001",
    }

    upload = client.post(
        "/api/uploads/media",
        headers=headers,
        files={"media": ("photo.png", _png_bytes(), "image/png")},
    )
    assert upload.status_code == 200, upload.text
    payload = upload.json()
    assert payload["status"] == "approved"
    filename = payload["filename"]
    assert payload["url"] == f"/api/media/{filename}"
    assert payload["media_url"] == f"/api/media/{filename}"
    assert payload["mime_type"] == "image/png"

    media_root = Path(get_settings().media_storage_root)
    public_file = media_root / filename
    quarantine_file = media_root / ".quarantine" / filename
    assert public_file.is_file()
    assert not quarantine_file.exists()

    retry = client.post(
        "/api/uploads/media",
        headers=headers,
        files={"media": ("photo.png", _png_bytes(), "image/png")},
    )
    assert retry.status_code == 200, retry.text
    assert retry.json()["filename"] == filename
    assert retry.json()["deduplicated"] is True

    media_url = payload["url"]
    # The owner can preview an approved upload immediately. Other users
    # cannot discover it until it is linked to a visible memory or profile.
    owner_preview = client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert owner_preview.status_code == 200
    unavailable = client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {other_token}"},
    )
    assert unavailable.status_code == 404

    memory = client.post(
        "/api/memories",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={
            "title": "Public media memory",
            "body": "A photo attached to a public memory",
            "type": "photo",
            "media_url": media_url,
            "privacy": "public",
            "post_type": "memory",
            "lat": 41.01,
            "lng": 28.97,
            "location_accuracy": 12.5,
            "location_captured_at": datetime.now(UTC).isoformat(),
        },
    )
    assert memory.status_code == 200, memory.text

    owner_read = client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {owner_token}", "Range": "bytes=0-7"},
    )
    assert owner_read.status_code == 206
    assert owner_read.content == b"\x89PNG\r\n\x1a\n"

    public_read = client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {other_token}", "Range": "bytes=0-7"},
    )
    assert public_read.status_code == 206
    assert public_read.content == b"\x89PNG\r\n\x1a\n"
    assert public_read.headers["content-range"].startswith("bytes 0-7/")

    blocked = client.post(
        f"/api/users/{owner_id}/block",
        headers={"Authorization": f"Bearer {other_token}"},
    )
    assert blocked.status_code == 200, blocked.text
    after_block = client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {other_token}"},
    )
    assert after_block.status_code == 404

    deleted = client.delete(
        f"/api/memories/{memory.json()['id']}",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert deleted.status_code == 200, deleted.text
    assert not public_file.exists()



def test_avatar_upload_and_profile_visibility_match_existing_social_contract(
    client: TestClient,
    monkeypatch,
) -> None:
    owner_id, owner_token = _register(client, "avatar-owner", "avatar-owner@example.com")
    _, viewer_token = _register(client, "avatar-viewer", "avatar-viewer@example.com")
    monkeypatch.setattr(media_routes, "prescreen_media", _safe_prescreen)

    upload = client.post(
        "/api/uploads/avatar",
        headers={"Authorization": f"Bearer {owner_token}"},
        files={"avatar": ("avatar.png", _png_bytes(), "image/png")},
    )
    assert upload.status_code == 200, upload.text
    avatar_url = upload.json()["url"]
    filename = upload.json()["filename"]
    assert avatar_url == f"/api/media/{filename}"

    # The owner can preview the just-uploaded approved image before the
    # profile update links it, while other users cannot discover it yet.
    owner_preview = client.get(
        avatar_url,
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert owner_preview.status_code == 200
    hidden_before_profile_update = client.get(
        avatar_url,
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert hidden_before_profile_update.status_code == 404

    profile = client.post(
        "/api/users/profile",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={
            "username": "avatar-owner",
            "bio": "Profile image owner",
            "avatar_url": avatar_url,
            "bio_font": "default",
            "bio_color": 12307199,
        },
    )
    assert profile.status_code == 200, profile.text
    assert profile.json()["user"]["avatar_url"] == avatar_url

    visible_avatar = client.get(
        avatar_url,
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert visible_avatar.status_code == 200

    blocked = client.post(
        f"/api/users/{owner_id}/block",
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert blocked.status_code == 200, blocked.text
    hidden_after_block = client.get(
        avatar_url,
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert hidden_after_block.status_code == 404



def test_avatar_field_is_compatible_and_review_queue_can_approve_media(
    client: TestClient,
    monkeypatch,
) -> None:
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

    monkeypatch.setattr(media_routes, "prescreen_media", _review_prescreen)
    upload = client.post(
        "/api/uploads/media",
        headers={"Authorization": f"Bearer {owner_token}", "X-Upload-Id": "moderate-image-001"},
        files={"media": ("image.png", _png_bytes(), "image/png")},
    )
    assert upload.status_code == 422
    assert upload.json()["code"] == "MEDIA_REVIEW_REQUIRED"

    settings = get_settings()
    monkeypatch.setattr(settings, "admin_user_ids", str(owner_id))
    media_root = Path(settings.media_storage_root)
    quarantine_files = list((media_root / ".quarantine").glob("*.png"))
    assert len(quarantine_files) == 1
    filename = quarantine_files[0].name
    queue = client.get(
        "/api/admin/media-moderation",
        params={"status": "review"},
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert queue.status_code == 200, queue.text
    matching = next(item for item in queue.json() if item["filename"] == filename)
    assert matching["status"] == "review"
    assert matching["user_id"] == owner_id
    assert matching["mime"] == "image/png"
    assert matching["provider"] == "test:moderation"
    assert matching["categories"] == ["violence"]

    admin_preview = client.get(
        f"/api/admin/media-moderation/{filename}/preview",
        headers={"Authorization": f"Bearer {owner_token}", "Range": "bytes=0-7"},
    )
    assert admin_preview.status_code == 206
    assert admin_preview.content == b"\x89PNG\r\n\x1a\n"
    assert admin_preview.headers["cache-control"] == "private, no-store"

    public_read_before = client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert public_read_before.status_code == 404

    approve = client.post(
        f"/api/admin/media-moderation/{filename}/resolve",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={"status": "approved"},
    )
    assert approve.status_code == 200
    assert approve.json()["filename"] == filename
    assert approve.json()["status"] == "approved"
    assert (media_root / filename).is_file()
    assert not (media_root / ".quarantine" / filename).exists()

    # Admin approval keeps the file private until the owner links it to the
    # profile. The profile write validates asset ownership and approval.
    profile = client.post(
        "/api/users/profile",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={
            "username": "media-admin-owner",
            "bio": "Approved media avatar",
            "avatar_url": f"/api/media/{filename}",
            "bio_font": "default",
            "bio_color": 12307199,
        },
    )
    assert profile.status_code == 200, profile.text

    public_read_after = client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert public_read_after.status_code == 200


def test_rejected_media_is_audited_and_never_published(
    client: TestClient,
    monkeypatch,
) -> None:
    owner_id, owner_token = _register(client, "media-reject-owner", "media-reject-owner@example.com")
    monkeypatch.setattr(media_routes, "prescreen_media", _reject_prescreen)
    upload = client.post(
        "/api/uploads/media",
        headers={
            "Authorization": f"Bearer {owner_token}",
            "X-Upload-Id": "media-reject-unique-001",
        },
        files={"media": ("reject.png", _png_bytes(), "image/png")},
    )
    assert upload.status_code == 422
    assert upload.json()["code"] == "MEDIA_CONTENT_REJECTED"

    settings = get_settings()
    monkeypatch.setattr(settings, "admin_user_ids", str(owner_id))
    queue = client.get(
        "/api/admin/media-moderation",
        params={"status": "rejected"},
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert queue.status_code == 200
    assert len(queue.json()) == 1
    entry = queue.json()[0]
    filename = entry["filename"]
    assert entry["status"] == "rejected"
    assert entry["categories"] == ["sexual"]

    media_root = Path(settings.media_storage_root)
    assert not (media_root / ".quarantine" / filename).exists()
    assert not (media_root / filename).exists()
    assert client.get(
        f"/api/media/{filename}",
        headers={"Authorization": f"Bearer {owner_token}"},
    ).status_code == 404
