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


@pytest.fixture
def client(tmp_path, monkeypatch):
    database_file = tmp_path / "world-test.sqlite3"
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
    monkeypatch.setattr(settings, "admin_user_ids", "")

    async def override_get_db():
        async with factory() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as test_client:
            yield test_client, settings
    finally:
        app.dependency_overrides.clear()
        asyncio.run(engine.dispose())


def _register(client: TestClient, username: str, email: str) -> tuple[int, str]:
    response = client.post(
        "/api/auth/register",
        json={"username": username, "email": email, "password": "BEN-safe-password-123"},
    )
    assert response.status_code == 200
    body = response.json()
    return body["user"]["id"], body["token"]


def _event_payload():
    now = datetime.now(UTC)
    return {
        "title": "BEN World Meetup",
        "description": "Community event",
        "category": "community",
        "location_name": "Istanbul",
        "latitude": 41.01,
        "longitude": 28.97,
        "starts_at": (now + timedelta(hours=2)).isoformat(),
        "ends_at": (now + timedelta(hours=4)).isoformat(),
        "capacity": 2,
    }


def test_world_event_moderation_rsvp_capacity_detail_and_chat(client) -> None:
    client, settings = client
    organizer_id, organizer_token = _register(client, "world-organizer", "world-organizer@example.com")
    attendee_id, attendee_token = _register(client, "world-attendee", "world-attendee@example.com")
    _, second_attendee_token = _register(client, "world-attendee-2", "world-attendee-2@example.com")
    _, third_attendee_token = _register(client, "world-attendee-3", "world-attendee-3@example.com")
    organizer = {"Authorization": f"Bearer {organizer_token}"}
    attendee = {"Authorization": f"Bearer {attendee_token}"}
    second_attendee = {"Authorization": f"Bearer {second_attendee_token}"}
    third_attendee = {"Authorization": f"Bearer {third_attendee_token}"}

    proposal = client.post("/api/world/events", headers=organizer, json=_event_payload())
    assert proposal.status_code == 201, proposal.text
    event_id = proposal.json()["id"]
    assert proposal.json()["status"] == "pending"

    bounds = {"south": "40.8", "west": "28.6", "north": "41.3", "east": "29.3"}
    assert client.get("/api/world/events", params=bounds).json()["items"] == []

    settings.admin_user_ids = str(organizer_id)
    queue = client.get("/api/admin/world-events", headers=organizer)
    assert queue.status_code == 200
    assert queue.json()["items"][0]["id"] == event_id

    activated = client.post(
        f"/api/admin/world-events/{event_id}/status",
        headers=organizer,
        json={"status": "active", "moderation_note": ""},
    )
    assert activated.status_code == 200
    assert activated.json()["status"] == "active"

    visible = client.get("/api/world/events", params=bounds)
    assert visible.status_code == 200
    assert visible.json()["items"][0]["location_name"] == "Istanbul"
    assert visible.json()["items"][0]["latitude"] == 41.01

    own_rsvp = client.post(
        f"/api/world/events/{event_id}/rsvp",
        headers=organizer,
        json={"status": "going"},
    )
    assert own_rsvp.status_code == 422

    rsvp = client.post(
        f"/api/world/events/{event_id}/rsvp",
        headers=attendee,
        json={"status": "going"},
    )
    assert rsvp.status_code == 200
    second_rsvp = client.post(
        f"/api/world/events/{event_id}/rsvp",
        headers=second_attendee,
        json={"status": "going"},
    )
    assert second_rsvp.status_code == 200
    full = client.post(
        f"/api/world/events/{event_id}/rsvp",
        headers=third_attendee,
        json={"status": "going"},
    )
    assert full.status_code == 409
    assert full.json()["code"] == "WORLD_EVENT_CAPACITY_FULL"

    detail = client.get(f"/api/world/events/{event_id}", headers=attendee)
    assert detail.status_code == 200
    assert detail.json()["event"]["going_count"] == 2
    assert detail.json()["event"]["my_rsvp"] == "going"

    chat = client.post(
        f"/api/world/events/{event_id}/chat",
        headers=attendee,
        json={"body": "See you there!"},
    )
    assert chat.status_code == 200
    messages = client.get(f"/api/world/events/{event_id}/chat", headers=organizer)
    assert messages.status_code == 200
    assert messages.json()["items"][0]["body"] == "See you there!"


def test_world_event_rejects_invalid_coordinates_and_dates(client) -> None:
    client, _ = client
    _, token = _register(client, "world-invalid", "world-invalid@example.com")
    headers = {"Authorization": f"Bearer {token}"}
    payload = _event_payload()
    payload["latitude"] = 91
    rejected = client.post("/api/world/events", headers=headers, json=payload)
    assert rejected.status_code == 422
    assert rejected.json()["code"] == "INVALID_WORLD_EVENT"


def test_map_ads_use_v369_fields_and_remain_draft_until_admin_activates(client) -> None:
    client, settings = client
    admin_id, token = _register(client, "map-ad-admin", "map-ad-admin@example.com")
    headers = {"Authorization": f"Bearer {token}"}
    settings.admin_user_ids = str(admin_id)
    now = datetime.now(UTC)

    created = client.post(
        "/api/admin/map-ads",
        headers=headers,
        json={
            "business_name": "BEN Cafe",
            "category": "cafe",
            "address": "İstanbul",
            "description": "Sponsored place",
            "lat": 41.01,
            "lng": 28.97,
            "website_url": "https://example.com",
            "starts_at": (now - timedelta(minutes=1)).isoformat(),
            "ends_at": (now + timedelta(days=1)).isoformat(),
        },
    )
    assert created.status_code == 200, created.text
    campaign_id = created.json()["id"]

    bounds = {"south": "40.8", "west": "28.6", "north": "41.3", "east": "29.3"}
    assert client.get("/api/map/ads", params=bounds).json()["items"] == []

    activated = client.post(
        f"/api/admin/map-ads/{campaign_id}/status",
        headers=headers,
        json={"status": "active"},
    )
    assert activated.status_code == 200

    ads = client.get("/api/map/ads", params=bounds)
    assert ads.status_code == 200
    assert len(ads.json()["items"]) == 1
    assert ads.json()["items"][0]["business_name"] == "BEN Cafe"
    assert ads.json()["items"][0]["is_sponsored"] is True
    assert ads.json()["items"][0]["sponsored_label"] == "Sponsorlu"


def test_featured_places_use_v369_schema_and_status_lifecycle(client) -> None:
    client, settings = client
    admin_id, token = _register(client, "place-admin", "place-admin@example.com")
    settings.admin_user_ids = str(admin_id)
    headers = {"Authorization": f"Bearer {token}"}
    now = datetime.now(UTC)
    created = client.post(
        "/api/admin/map/featured-places",
        headers=headers,
        json={
            "title": "BEN Museum",
            "kind": "featured_place",
            "description": "Featured place",
            "category": "culture",
            "lat": 41.01,
            "lng": 28.97,
            "address": "Istanbul",
            "action_label": "Keşfet",
            "action_url": "https://example.com/museum",
            "starts_at": (now - timedelta(minutes=1)).isoformat(),
            "ends_at": (now + timedelta(days=2)).isoformat(),
        },
    )
    assert created.status_code == 200, created.text
    place_id = created.json()["id"]

    bounds = {"south": "40.8", "west": "28.6", "north": "41.3", "east": "29.3"}
    assert client.get("/api/map/featured-places", params=bounds).json()["items"] == []
    activated = client.post(
        f"/api/admin/map/featured-places/{place_id}/status",
        headers=headers,
        json={"status": "active"},
    )
    assert activated.status_code == 200
    public = client.get("/api/map/featured-places", params=bounds)
    assert public.status_code == 200
    assert public.json()["items"][0]["action_url"] == "https://example.com/museum"
