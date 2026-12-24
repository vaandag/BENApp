import pytest
from datetime import UTC, datetime

import asyncio
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.database import get_db
from app.main import app
from app.models import Base


@pytest.fixture
def client(tmp_path):
    database_file = tmp_path / "collections-test.sqlite3"
    engine = create_async_engine(f"sqlite+aiosqlite:///{database_file}", poolclass=NullPool)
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


def _register(client: TestClient, username: str, email: str) -> tuple[int, str]:
    response = client.post("/api/auth/register", json={
        "username": username,
        "email": email,
        "password": "BEN-safe-password-123",
    })
    assert response.status_code == 200
    body = response.json()
    return body["user"]["id"], body["token"]


def _create_memory(client: TestClient, token: str, client_id: str) -> int:
    now = datetime.now(UTC)
    response = client.post("/api/memories", headers={"Authorization": f"Bearer {token}"}, json={
        "title": "Collection memory",
        "body": "Memory body",
        "type": "text",
        "privacy": "private",
        "post_type": "memory",
        "client_id": client_id,
        "lat": 41.01,
        "lng": 28.97,
        "location_accuracy": 8,
        "location_captured_at": now.isoformat(),
    })
    assert response.status_code == 200, response.text
    return response.json()["id"]


def test_collection_crud_ownership_and_memory_paging(client: TestClient) -> None:
    _, owner_token = _register(client, "collection-owner", "collection-owner@example.com")
    _, other_token = _register(client, "collection-other", "collection-other@example.com")
    headers = {"Authorization": f"Bearer {owner_token}"}
    memory_a = _create_memory(client, owner_token, "collection-memory-a")
    _create_memory(client, owner_token, "collection-memory-b")

    created = client.post("/api/collections", headers=headers, json={
        "name": "İstanbul",
        "description": "Şehir anılarım",
        "is_favorite": True,
    })
    assert created.status_code == 200
    collection = created.json()["collection"]
    assert collection["item_count"] == 0
    collection_id = collection["id"]

    assert client.get("/api/collections", headers=headers).json()[0]["id"] == collection_id
    assert client.post(f"/api/collections/{collection_id}/memories", headers=headers,
                       json={"memory_id": str(memory_a)}).status_code == 200
    assert client.post(f"/api/collections/{collection_id}/memories", headers=headers,
                       json={"memory_id": "collection-memory-b"}).status_code == 200
    first_page = client.get(f"/api/collections/{collection_id}/memories",
                            headers=headers, params={"limit": 1})
    assert first_page.status_code == 200
    assert len(first_page.json()) == 1
    next_page = client.get(f"/api/collections/{collection_id}/memories",
                           headers=headers, params={"limit": 1, "before_id": first_page.json()[0]["id"]})
    assert next_page.status_code == 200
    assert len(next_page.json()) == 1

    forbidden = client.post(f"/api/collections/{collection_id}", headers={"Authorization": f"Bearer {other_token}"}, json={"name":"Hacked"})
    assert forbidden.status_code == 404
    update = client.post(f"/api/collections/{collection_id}", headers=headers, json={
        "name": "İstanbul 2026",
        "description": None,
        "is_favorite": False,
    })
    assert update.status_code == 200
    assert update.json()["collection"]["is_favorite"] is False
    assert client.delete(f"/api/collections/{collection_id}", headers=headers).status_code == 200


def test_collection_import_is_idempotent_and_rejects_other_owners(client: TestClient) -> None:
    _, owner_token = _register(client, "collection-import", "collection-import@example.com")
    _, other_token = _register(client, "collection-owner-2", "collection-owner-2@example.com")
    owned_memory = _create_memory(client, owner_token, "my-client-memory")
    _create_memory(client, other_token, "other-client-memory")
    headers = {"Authorization": f"Bearer {owner_token}"}
    payload = {"collections": [{
        "legacy_id": "legacy-favourites",
        "name": "Favoriler",
        "description": "",
        "is_favorite": True,
        "memory_ids": [str(owned_memory), "other-client-memory", "my-client-memory"],
    }]}
    first = client.post("/api/collections/import", headers=headers, json=payload)
    assert first.status_code == 200
    assert first.json() == {"ok": True, "collections_created": 1, "memberships_added": 1}
    second = client.post("/api/collections/import", headers=headers, json=payload)
    assert second.status_code == 200
    assert second.json() == {"ok": True, "collections_created": 0, "memberships_added": 0}
