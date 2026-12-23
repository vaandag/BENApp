import asyncio
from datetime import UTC, datetime, timedelta

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.api.routes import media as media_routes
from app.api.routes.memories import validate_current_world_location
from app.database import get_db
from app.main import app
from app.models import Base
from app.services.media_moderation import MediaPrescreenResult


@pytest.fixture
def client(tmp_path):
    database_file = tmp_path / "memory-test.sqlite3"
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{database_file}",
        poolclass=NullPool,
    )
    factory = async_sessionmaker(engine, expire_on_commit=False, autoflush=False)

    async def create_schema() -> None:
        async with engine.begin() as connection:
            await connection.run_sync(Base.metadata.create_all)

    asyncio.run(create_schema())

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


def _location_payload(**changes):
    payload = {
        "lat": 41.01,
        "lng": 28.97,
        "location_accuracy": 12.5,
        "location_captured_at": datetime.now(UTC).isoformat(),
    }
    payload.update(changes)
    return payload


def test_current_world_location_requires_fresh_accurate_coordinates() -> None:
    accepted = validate_current_world_location(_location_payload())
    assert accepted["lat"] == pytest.approx(41.01)
    assert accepted["lng"] == pytest.approx(28.97)

    with pytest.raises(Exception):
        validate_current_world_location(_location_payload(location_accuracy=151))

    with pytest.raises(Exception):
        validate_current_world_location(
            _location_payload(location_captured_at=(datetime.now(UTC) - timedelta(seconds=31)).isoformat())
        )

    with pytest.raises(Exception):
        validate_current_world_location(_location_payload(lat=91))


def test_create_memory_requires_fresh_location_and_keeps_idempotency(client: TestClient) -> None:
    _, token = _register(client, "map-author", "map-author@example.com")
    headers = {"Authorization": f"Bearer {token}"}
    payload = {
        "title": "BEN World",
        "body": "Current location memory",
        "type": "text",
        "privacy": "public",
        "post_type": "memory",
        "client_id": "device-draft-001",
        **_location_payload(),
    }

    first = client.post("/api/memories", json=payload, headers=headers)
    assert first.status_code == 200
    assert first.json()["deduplicated"] is False

    retry = client.post("/api/memories", json=payload, headers=headers)
    assert retry.status_code == 200
    assert retry.json()["id"] == first.json()["id"]
    assert retry.json()["deduplicated"] is True

    stale = {**payload, "client_id": "stale-draft", **_location_payload(
        location_captured_at=(datetime.now(UTC) - timedelta(seconds=31)).isoformat()
    )}
    rejected = client.post("/api/memories", json=stale, headers=headers)
    assert rejected.status_code == 422
    assert rejected.json()["code"] == "CURRENT_LOCATION_REQUIRED"


def test_map_discovery_and_density_respect_public_viewport(client: TestClient) -> None:
    _, author_token = _register(client, "map-public", "map-public@example.com")
    _, viewer_token = _register(client, "map-viewer", "map-viewer@example.com")
    created = client.post(
        "/api/memories",
        headers={"Authorization": f"Bearer {author_token}"},
        json={
            "title": "Istanbul memory",
            "body": "public map item",
            "type": "text",
            "privacy": "public",
            "post_type": "memory",
            **_location_payload(),
        },
    )
    assert created.status_code == 200

    params = {
        "south": "40.9",
        "west": "28.7",
        "north": "41.2",
        "east": "29.2",
        "limit": "20",
    }
    headers = {"Authorization": f"Bearer {viewer_token}"}
    page = client.get("/api/memories/map", params=params, headers=headers)
    assert page.status_code == 200
    assert page.json()["total_count"] == 1
    assert page.json()["items"][0]["title"] == "Istanbul memory"

    density = client.get(
        "/api/memories/map-density",
        params={**params, "cell_size": "0.05"},
        headers=headers,
    )
    assert density.status_code == 200
    assert density.json()["total_count"] == 1
    assert density.json()["cells"][0]["count"] == 1


def test_map_bounds_allow_antimeridian_crossing_and_reject_invalid_ranges(client: TestClient) -> None:
    _, token = _register(client, "map-bounds", "map-bounds@example.com")
    headers = {"Authorization": f"Bearer {token}"}
    crossing = client.get(
        "/api/memories/map",
        params={"south": "-10", "west": "170", "north": "10", "east": "-170"},
        headers=headers,
    )
    assert crossing.status_code == 200

    invalid = client.get(
        "/api/memories/map",
        params={"south": "12", "west": "10", "north": "-12", "east": "20"},
        headers=headers,
    )
    assert invalid.status_code == 422



def test_memory_accepts_only_approved_media_owned_by_the_publishing_user(
    client: TestClient,
    monkeypatch,
) -> None:
    owner_id, owner_token = _register(client, "media-memory-owner", "media-memory-owner@example.com")
    _viewer_id, viewer_token = _register(client, "media-memory-viewer", "media-memory-viewer@example.com")

    async def safe_prescreen(path, mime_type):
        assert path.is_file()
        assert mime_type == "image/png"
        return MediaPrescreenResult(
            provider="test:moderation",
            flagged=False,
            categories={},
            checked_at=datetime.now(UTC),
            error_code="",
        )

    monkeypatch.setattr(media_routes, "prescreen_media", safe_prescreen)
    upload = client.post(
        "/api/uploads/media",
        headers={
            "Authorization": f"Bearer {owner_token}",
            "X-Upload-Id": "memory-photo-upload-001",
        },
        files={"media": ("memory.png", b"\x89PNG\r\n\x1a\nBEN-MEMORY", "image/png")},
    )
    assert upload.status_code == 200, upload.text
    media_url = upload.json()["url"]

    memory_payload = {
        "title": "Approved map photo",
        "body": "A current place memory",
        "type": "photo",
        "media_url": media_url,
        "privacy": "public",
        "post_type": "memory",
        **_location_payload(),
    }
    created = client.post(
        "/api/memories",
        headers={"Authorization": f"Bearer {owner_token}"},
        json=memory_payload,
    )
    assert created.status_code == 200, created.text
    stored = client.get(
        f"/api/memories/{created.json()['id']}",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert stored.status_code == 200, stored.text
    assert stored.json()["media_url"] == media_url

    other_user = client.post(
        "/api/memories",
        headers={"Authorization": f"Bearer {viewer_token}"},
        json={**memory_payload, **_location_payload()},
    )
    assert other_user.status_code == 422
    assert other_user.json()["code"] == "MEDIA_NOT_APPROVED"


def test_non_text_memory_requires_a_compatible_approved_media_asset(client: TestClient) -> None:
    _user_id, token = _register(client, "media-required-user", "media-required@example.com")
    response = client.post(
        "/api/memories",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "title": "Missing photo",
            "body": "",
            "type": "photo",
            "privacy": "public",
            "post_type": "memory",
            **_location_payload(),
        },
    )
    assert response.status_code == 422
    assert response.json()["code"] == "MEDIA_REQUIRED"
