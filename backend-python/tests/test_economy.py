import asyncio

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base
from app.models.identity import User


@pytest.fixture
def client(tmp_path, monkeypatch):
    database_file = tmp_path / "economy-test.sqlite3"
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
            yield test_client, settings, factory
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


def test_wallet_ledger_and_progression_summary(client) -> None:
    client, settings, factory = client
    user_id, token = _register(client, "economy-owner", "economy-owner@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    async def grant_test_balance() -> None:
        async with factory() as session:
            user = await session.get(User, user_id)
            user.coins = 125
            user.xp = 240
            await session.commit()

    asyncio.run(grant_test_balance())

    wallet = client.get("/api/coins/wallet", headers=headers)
    assert wallet.status_code == 200
    assert wallet.json()["coins"] == 125

    progression = client.get("/api/progression", headers=headers)
    assert progression.status_code == 200
    assert progression.json()["xp"] == 240
    assert progression.json()["coins"] == 125
    assert progression.json()["badges"] == []


def test_gift_catalog_is_admin_managed(client) -> None:
    client, settings, _ = client
    admin_id, token = _register(client, "gift-admin", "gift-admin@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    denied = client.post(
        "/api/admin/live/gifts",
        headers=headers,
        json={"gift_key": "rose", "title": "Rose", "coin_cost": 10},
    )
    assert denied.status_code == 403

    settings.admin_user_ids = str(admin_id)
    created = client.post(
        "/api/admin/live/gifts",
        headers=headers,
        json={"gift_key": "rose", "title": "Rose", "coin_cost": 10, "enabled": True},
    )
    assert created.status_code == 200

    catalog = client.get("/api/live/gifts/catalog", headers=headers)
    assert catalog.status_code == 200
    assert catalog.json() == [{"gift_key": "rose", "title": "Rose", "coin_cost": 10}]


def test_live_gift_fails_closed_without_platform_split_configuration(client) -> None:
    client, settings, _ = client
    _, sender_token = _register(client, "gift-sender", "gift-sender@example.com")
    _, creator_token = _register(client, "gift-creator", "gift-creator@example.com")
    sender = {"Authorization": f"Bearer {sender_token}"}
    creator = {"Authorization": f"Bearer {creator_token}"}

    live = client.post(
        "/api/live",
        headers=creator,
        json={"title": "Gift test", "host_peer_id": "gift-host-peer-001"},
    )
    assert live.status_code == 200
    response = client.post(
        f"/api/live/{live.json()['id']}/gift",
        headers=sender,
        json={"gift_key": "rose", "idempotency_key": "gift-idempotency-0001"},
    )
    assert response.status_code == 503
    assert response.json()["code"] == "ECONOMY_NOT_CONFIGURED"


def test_store_purchase_verification_is_disabled_until_receipt_provider_is_configured(client) -> None:
    client, _, _ = client
    _, token = _register(client, "store-buyer", "store-buyer@example.com")
    response = client.post(
        "/api/products/purchase/verify",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "platform": "ios",
            "product_id": "ben_coins_small",
            "transaction_id": "transaction-test-only",
            "receipt": "not-a-real-receipt",
        },
    )
    assert response.status_code == 503
    assert response.json()["code"] == "PURCHASE_VERIFICATION_NOT_CONFIGURED"
