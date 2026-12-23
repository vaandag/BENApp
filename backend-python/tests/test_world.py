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
        "venue": "Istanbul",
        "starts_at": (now + timedelta(hours=2)).isoformat(),
        "ends_at": (now + timedelta(hours=4)).isoformat(),
        "lat": 41.01,
        "lng": 28.97,
        "location_accuracy": 9,
        "location_captured_at": now.isoformat(),
    }


def test_world_event_moderation_rsvp_and_chat(client) -> None:
    client, settings = client
    organizer_id, organizer_token = _register(client, "world-organizer", "world-organizer@example.com")
    attendee_id, attendee_token = _register(client, "world-attendee", "world-attendee@example.com")
    organizer = {"Authorization": f"Bearer {organizer_token}"}
    attendee = {"Authorization": f"Bearer {attendee_token}"}

    proposal = client.post("/api/world/events", headers=organizer, json=_event_payload())
    assert proposal.status_code == 200
    event_id = proposal.json()["id"]
    assert proposal.json()["status"] == "pending"

    bounds = {"south": "40.8", "west": "28.6", "north": "41.3", "east": "29.3"}
    assert client.get("/api/world/events", params=bounds).json() == []

    settings.admin_user_ids = str(organizer_id)
    queue = client.get("/api/admin/world-events", headers=organizer)
    assert queue.status_code == 200
    assert queue.json()["items"][0]["id"] == event_id

    approved = client.post(
        f"/api/admin/world-events/{event_id}/status",
        headers=organizer,
        json={"status": "approved"},
    )
    assert approved.status_code == 200
    visible = client.get("/api/world/events", params=bounds)
    assert visible.status_code == 200
    assert visible.json()[0]["id"] == event_id

    rsvp = client.post(
        f"/api/world/events/{event_id}/rsvp",
        headers=attendee,
        json={"status": "going"},
    )
    assert rsvp.status_code == 200
    detail = client.get(f"/api/world/events/{event_id}", headers=attendee)
    assert detail.status_code == 200
    assert detail.json()["attendee_count"] == 1
    assert detail.json()["my_rsvp"] == "going"

    chat = client.post(
        f"/api/world/events/{event_id}/chat",
        headers=attendee,
        json={"body": "See you there!"},
    )
    assert chat.status_code == 200
    messages = client.get(f"/api/world/events/{event_id}/chat", headers=organizer)
    assert messages.status_code == 200
    assert messages.json()[0]["body"] == "See you there!"


def test_world_event_rejects_stale_location_and_unapproved_visibility(client) -> None:
    client, settings = client
    _, token = _register(client, "world-stale", "world-stale@example.com")
    headers = {"Authorization": f"Bearer {token}"}
    payload = _event_payload()
    payload["location_captured_at"] = (datetime.now(UTC) - timedelta(seconds=45)).isoformat()
    rejected = client.post("/api/world/events", headers=headers, json=payload)
    assert rejected.status_code == 422
    assert rejected.json()["code"] == "CURRENT_LOCATION_REQUIRED"


def test_map_ads_are_draft_until_admin_activates_them(client) -> None:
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
            "title": "Opening offer",
            "description": "Sponsored place",
            "lat": 41.01,
            "lng": 28.97,
            "radius_meters": 750,
            "starts_at": (now - timedelta(minutes=1)).isoformat(),
            "ends_at": (now + timedelta(days=1)).isoformat(),
        },
    )
    assert created.status_code == 200
    campaign_id = created.json()["id"]

    bounds = {"south": "40.8", "west": "28.6", "north": "41.3", "east": "29.3"}
    assert client.get("/api/map/ads", params=bounds).json() == []

    activated = client.post(
        f"/api/admin/map-ads/{campaign_id}/status",
        headers=headers,
        json={"status": "active"},
    )
    assert activated.status_code == 200

    ads = client.get("/api/map/ads", params=bounds)
    assert ads.status_code == 200
    assert len(ads.json()) == 1
    assert ads.json()[0]["is_sponsored"] is True
    assert ads.json()[0]["sponsored_label"] == "Sponsorlu"


def test_featured_places_admin_create_and_search(client) -> None:
    client, settings = client
    admin_id, token = _register(client, "place-admin", "place-admin@example.com")
    settings.admin_user_ids = str(admin_id)
    headers = {"Authorization": f"Bearer {token}"}
    created = client.post(
        "/api/admin/world/featured-places",
        headers=headers,
        json={
            "title": "BEN Museum",
            "description": "Featured place",
            "category": "culture",
            "lat": 41.01,
            "lng": 28.97,
            "address": "Istanbul",
        },
    )
    assert created.status_code == 200
    searched = client.get("/api/world/places/search", params={"q": "Museum"})
    assert searched.status_code == 200
    assert searched.json()[0]["title"] == "BEN Museum"
