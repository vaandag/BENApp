import asyncio
from datetime import UTC, datetime, timedelta

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import update
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.database import get_db
from app.main import app
from app.models import Base
from app.models.clans import ClanEvent


@pytest.fixture
def client(tmp_path):
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{tmp_path / 'clans-test.sqlite3'}",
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
        with TestClient(app) as test_client:
            yield test_client, factory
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
    body = response.json()
    return body["user"]["id"], body["token"]


def _event_payload():
    now = datetime.now(UTC)
    return {
        "title": "Sahil buluşması",
        "description": "Fotoğraf yürüyüşü",
        "location_name": "Moda sahili",
        "latitude": 40.9841,
        "longitude": 29.0252,
        "starts_at": (now + timedelta(hours=2)).isoformat(),
        "ends_at": (now + timedelta(hours=4)).isoformat(),
        "capacity": 3,
    }


def test_clan_membership_approval_roles_messages_and_close(client):
    client, _ = client
    owner_id, owner_token = _register(client, "clan-owner", "clan-owner@example.com")
    member_id, member_token = _register(client, "clan-member", "clan-member@example.com")
    _, outsider_token = _register(client, "clan-outsider", "clan-outsider@example.com")
    owner = {"Authorization": f"Bearer {owner_token}"}
    member = {"Authorization": f"Bearer {member_token}"}
    outsider = {"Authorization": f"Bearer {outsider_token}"}

    created = client.post("/api/clans", headers=owner, json={
        "name": "Fotoğrafçılar",
        "description": "Şehirde görsel keşif",
        "category": "Fotoğraf",
        "join_policy": "approval",
    })
    assert created.status_code == 201, created.text
    clan_id = created.json()["clan"]["id"]
    assert created.json()["clan"]["membership_role"] == "owner"

    request = client.post(f"/api/clans/{clan_id}/join", headers=member)
    assert request.status_code == 200
    assert request.json()["status"] == "pending"

    pending_detail = client.get(f"/api/clans/{clan_id}", headers=member)
    assert pending_detail.status_code == 200
    assert pending_detail.json()["clan"]["membership_status"] == "pending"

    forbidden_messages = client.get(f"/api/clans/{clan_id}/messages", headers=member)
    assert forbidden_messages.status_code == 403

    requests = client.get(f"/api/clans/{clan_id}/requests", headers=owner)
    assert requests.status_code == 200
    assert requests.json()[0]["user_id"] == member_id
    approved = client.post(f"/api/clans/{clan_id}/requests/{member_id}", headers=owner,
                           json={"decision": "approve"})
    assert approved.status_code == 200
    assert approved.json()["approved"] is True

    role = client.post(f"/api/clans/{clan_id}/members/{member_id}/role", headers=owner,
                       json={"role": "admin"})
    assert role.status_code == 200
    assert role.json()["role"] == "admin"

    message = client.post(f"/api/clans/{clan_id}/messages", headers=member,
                          json={"body": "Merhaba klan"})
    assert message.status_code == 200
    messages = client.get(f"/api/clans/{clan_id}/messages", headers=owner)
    assert messages.status_code == 200
    assert messages.json()[0]["body"] == "Merhaba klan"
    assert messages.json()[0]["username"] == "clan-member"

    demoted = client.post(f"/api/clans/{clan_id}/members/{member_id}/role", headers=owner,
                          json={"role": "member"})
    assert demoted.status_code == 200
    removed = client.post(f"/api/clans/{clan_id}/members/{member_id}/remove", headers=owner)
    assert removed.status_code == 200
    assert client.get(f"/api/clans/{clan_id}/messages", headers=member).status_code == 403

    closed = client.post(f"/api/clans/{clan_id}/close", headers=owner)
    assert closed.status_code == 200
    assert client.get(f"/api/clans/{clan_id}", headers=outsider).status_code == 404


def test_clan_open_join_list_leave_and_owner_cannot_leave(client):
    client, _ = client
    _, owner_token = _register(client, "open-clan-owner", "open-clan-owner@example.com")
    _, member_token = _register(client, "open-clan-member", "open-clan-member@example.com")
    owner = {"Authorization": f"Bearer {owner_token}"}
    member = {"Authorization": f"Bearer {member_token}"}

    created = client.post("/api/clans", headers=owner, json={
        "name": "İstanbul Kaşifleri",
        "description": "",
        "category": "Keşif",
        "join_policy": "open",
    })
    assert created.status_code == 201
    clan_id = created.json()["clan"]["id"]

    joined = client.post(f"/api/clans/{clan_id}/join", headers=member)
    assert joined.status_code == 200
    assert joined.json()["status"] == "active"

    mine = client.get("/api/clans", headers=member, params={"scope": "mine"})
    assert mine.status_code == 200
    assert mine.json()[0]["id"] == clan_id

    owner_leave = client.post(f"/api/clans/{clan_id}/leave", headers=owner)
    assert owner_leave.status_code == 409
    left = client.post(f"/api/clans/{clan_id}/leave", headers=member)
    assert left.status_code == 200
    assert left.json()["left"] is True


def test_clan_events_rsvp_capacity_cancellation_and_attendance(client):
    client, factory = client
    _, owner_token = _register(client, "activity-owner", "activity-owner@example.com")
    attendee_id, attendee_token = _register(client, "activity-attendee", "activity-attendee@example.com")
    _, second_token = _register(client, "activity-second", "activity-second@example.com")
    owner = {"Authorization": f"Bearer {owner_token}"}
    attendee = {"Authorization": f"Bearer {attendee_token}"}
    second = {"Authorization": f"Bearer {second_token}"}

    clan = client.post("/api/clans", headers=owner, json={
        "name": "Sahil Ekibi", "description": "", "category": "Sosyal", "join_policy": "open",
    })
    clan_id = clan.json()["clan"]["id"]
    assert client.post(f"/api/clans/{clan_id}/join", headers=attendee).json()["status"] == "active"
    assert client.post(f"/api/clans/{clan_id}/join", headers=second).json()["status"] == "active"

    created = client.post(f"/api/clans/{clan_id}/events", headers=owner, json=_event_payload())
    assert created.status_code == 201, created.text
    event_id = created.json()["id"]

    assert client.post(f"/api/clans/{clan_id}/events/{event_id}/rsvp", headers=attendee,
                       json={"status": "going"}).status_code == 200
    assert client.post(f"/api/clans/{clan_id}/events/{event_id}/rsvp", headers=second,
                       json={"status": "going"}).status_code == 200

    async def move_event_start_to_past():
        async with factory() as session:
            await session.execute(
                update(ClanEvent)
                .where(ClanEvent.id == event_id)
                .values(starts_at=datetime.now(UTC) - timedelta(minutes=5))
            )
            await session.commit()

    asyncio.run(move_event_start_to_past())

    attendance = client.post(f"/api/clans/{clan_id}/events/{event_id}/attendance",
                             headers=owner, json={"user_id": attendee_id})
    assert attendance.status_code == 200
    activities = client.get(f"/api/clans/{clan_id}/activities", headers=owner)
    assert activities.status_code == 200
    event = activities.json()["events"][0]
    assert event["id"] == event_id
    assert event["attended_count"] == 1
    assert event["going_count"] == 2

    canceled = client.post(f"/api/clans/{clan_id}/events/{event_id}/cancel", headers=owner)
    assert canceled.status_code == 200
    assert client.get(f"/api/clans/{clan_id}/activities", headers=owner).json()["events"] == []


def test_clan_mission_contribution_is_idempotent_and_uses_geofence(client):
    client, _ = client
    _, owner_token = _register(client, "mission-owner", "mission-owner@example.com")
    _, member_token = _register(client, "mission-member", "mission-member@example.com")
    owner = {"Authorization": f"Bearer {owner_token}"}
    member = {"Authorization": f"Bearer {member_token}"}

    clan = client.post("/api/clans", headers=owner, json={
        "name": "Gezginler", "description": "", "category": "Keşif", "join_policy": "open",
    })
    clan_id = clan.json()["clan"]["id"]
    assert client.post(f"/api/clans/{clan_id}/join", headers=member).json()["status"] == "active"

    mission = client.post(f"/api/clans/{clan_id}/missions", headers=owner, json={
        "title": "İki noktayı keşfet",
        "description": "Klan görevi",
        "target_count": 2,
        "ends_at": (datetime.now(UTC) + timedelta(days=3)).isoformat(),
        "location_name": "Moda sahili",
        "latitude": 40.9841,
        "longitude": 29.0252,
    })
    assert mission.status_code == 201, mission.text
    mission_id = mission.json()["id"]

    payload = {"latitude": 40.9842, "longitude": 29.0253, "accuracy": 12}
    first = client.post(f"/api/clans/{clan_id}/missions/{mission_id}/contribute",
                        headers=member, json=payload)
    assert first.status_code == 200, first.text
    assert first.json()["already_contributed"] is False
    replay = client.post(f"/api/clans/{clan_id}/missions/{mission_id}/contribute",
                         headers=member, json=payload)
    assert replay.status_code == 200
    assert replay.json()["already_contributed"] is True
    far = client.post(f"/api/clans/{clan_id}/missions/{mission_id}/contribute",
                      headers=owner, json={"latitude": 41.2, "longitude": 29.2, "accuracy": 10})
    assert far.status_code == 403

    activities = client.get(f"/api/clans/{clan_id}/activities", headers=owner)
    mission_row = activities.json()["missions"][0]
    assert mission_row["progress_count"] == 1
    assert mission_row["viewer_contributed"] is False
    canceled = client.post(f"/api/clans/{clan_id}/missions/{mission_id}/cancel", headers=owner)
    assert canceled.status_code == 200


def test_clan_map_events_respect_private_join_policy(client):
    client, _ = client
    _, owner_token = _register(client, "private-map-owner", "private-map-owner@example.com")
    _, outsider_token = _register(client, "private-map-outsider", "private-map-outsider@example.com")
    owner = {"Authorization": f"Bearer {owner_token}"}
    outsider = {"Authorization": f"Bearer {outsider_token}"}
    clan = client.post("/api/clans", headers=owner, json={
        "name": "Kapalı Fotoğrafçılar", "description": "", "category": "Fotoğraf", "join_policy": "approval",
    })
    clan_id = clan.json()["clan"]["id"]
    created = client.post(f"/api/clans/{clan_id}/events", headers=owner, json=_event_payload())
    assert created.status_code == 201
    bounds = {"south": "40.9", "west": "29.0", "north": "41.1", "east": "29.1"}
    hidden = client.get("/api/map/clan-events", headers=outsider, params=bounds)
    assert hidden.status_code == 200
    assert hidden.json()["events"] == []
    visible = client.get("/api/map/clan-events", headers=owner, params=bounds)
    assert visible.status_code == 200
    assert visible.json()["events"][0]["clan_name"] == "Kapalı Fotoğrafçılar"
