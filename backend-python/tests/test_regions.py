import asyncio

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.api.routes import regions as region_routes
from app.database import get_db
from app.main import app
from app.models import Base


@pytest.fixture
def client(tmp_path):
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{tmp_path / 'regions-test.sqlite3'}",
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
            yield test_client
    finally:
        app.dependency_overrides.clear()
        asyncio.run(engine.dispose())


def test_region_resolve_is_cached_and_returns_client_contract(client, monkeypatch):
    client, _ = client
    calls = []

    async def fake_reverse(lat, lng):
        calls.append((lat, lng))
        return {"address": {"city": "İstanbul", "country_code": "tr"}}

    monkeypatch.setattr(region_routes, "_reverse_geocode", fake_reverse)
    first = client.get("/api/regions/resolve", params={"lat": "41.0082", "lng": "28.9784"})
    second = client.get("/api/regions/resolve", params={"lat": "41.0083", "lng": "28.9783"})
    assert first.status_code == 200, first.text
    assert first.json() == {
        "ok": True, "region": "İstanbul", "country": "TR", "lat": 41.0082, "lng": 28.9784,
    }
    assert second.status_code == 200
    assert len(calls) == 1


def test_regional_room_is_idempotent_and_messages_respect_blocks(client, monkeypatch):
    client, _ = client
    async def fake_reverse(lat, lng):
        return {"address": {"city": "İstanbul", "country_code": "tr"}}
    monkeypatch.setattr(region_routes, "_reverse_geocode", fake_reverse)
    one = client.post("/api/auth/register", json={
        "username": "region-owner", "email": "region-owner@example.com", "password": "BEN-safe-password-123",
    }).json()
    two = client.post("/api/auth/register", json={
        "username": "region-other", "email": "region-other@example.com", "password": "BEN-safe-password-123",
    }).json()
    owner = {"Authorization": f"Bearer {one['token']}"}
    other = {"Authorization": f"Bearer {two['token']}"}
    room = client.get("/api/regional/rooms", params={"lat": "41.01", "lng": "28.97"})
    assert room.status_code == 200, room.text
    room_id = room.json()["room"]["id"]
    sent = client.post("/api/regional/messages", headers=owner, json={"room_id": room_id, "body": "Merhaba İstanbul"})
    assert sent.status_code == 200, sent.text
    visible = client.get("/api/regional/messages", headers=other, params={"room_id": room_id})
    assert visible.status_code == 200
    assert visible.json()[0]["body"] == "Merhaba İstanbul"
    target_id = one["user"]["id"]
    blocked = client.post(f"/api/users/{target_id}/block", headers=other)
    assert blocked.status_code == 200, blocked.text
    hidden = client.get("/api/regional/messages", headers=other, params={"room_id": room_id})
    assert hidden.status_code == 200
    assert hidden.json() == []
