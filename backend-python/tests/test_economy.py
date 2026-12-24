import asyncio

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base
from app.models.connect import LiveGift, Notification
from app.models.economy import CoinTransaction, CreatorEarningsLedger
from app.models.identity import User


@pytest.fixture
def client(tmp_path, monkeypatch):
    monkeypatch.delenv("BEN_LIVE_BROADCASTING_ENABLED", raising=False)
    get_settings.cache_clear()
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

    async def override_get_db():
        async with factory() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as test_client:
            yield test_client, factory
    finally:
        app.dependency_overrides.clear()
        get_settings.cache_clear()
        asyncio.run(engine.dispose())


def _register(client: TestClient, username: str, email: str) -> tuple[int, str]:
    response = client.post(
        "/api/auth/register",
        json={"username": username, "email": email, "password": "BEN-safe-password-123"},
    )
    assert response.status_code == 200
    body = response.json()
    return body["user"]["id"], body["token"]


def test_v369_wallet_catalog_products_and_progression_contract(client) -> None:
    client, factory = client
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
    assert wallet.json()["available_coins"] == 125
    assert wallet.json()["transactions"] == []
    assert wallet.json()["purchases"] == []

    catalog = client.get("/api/live/gifts/catalog", headers=headers)
    assert catalog.status_code == 410
    assert catalog.json()["code"] == "LIVE_FEATURE_DISABLED"

    earnings = client.get("/api/creator/earnings", headers=headers)
    assert earnings.status_code == 410
    assert earnings.json()["code"] == "LIVE_FEATURE_DISABLED"

    products = client.get("/api/coins/products", headers=headers)
    assert products.status_code == 200
    assert products.json()["purchases_enabled"] is False
    assert products.json()["packages"] == []

    progression = client.get("/api/progression", headers=headers)
    assert progression.status_code == 200
    assert progression.json()["xp"] == 240
    assert progression.json()["coins"] == 125


def test_v369_coin_gift_is_atomic_and_idempotent(client) -> None:
    client, factory = client
    sender_id, sender_token = _register(client, "coin-sender", "coin-sender@example.com")
    recipient_id, recipient_token = _register(client, "coin-recipient", "coin-recipient@example.com")
    headers = {"Authorization": f"Bearer {sender_token}"}

    async def grant_balance() -> None:
        async with factory() as session:
            sender = await session.get(User, sender_id)
            sender.coins = 100
            await session.commit()

    asyncio.run(grant_balance())

    payload = {"to_user": recipient_id, "amount": 30, "idempotency_key": "coin-gift-key-0001"}
    sent = client.post("/api/coins/gift", headers=headers, json=payload)
    assert sent.status_code == 200, sent.text
    replay = client.post("/api/coins/gift", headers=headers, json=payload)
    assert replay.status_code == 200, replay.text

    conflict = client.post(
        "/api/coins/gift",
        headers=headers,
        json={"to_user": recipient_id, "amount": 20, "idempotency_key": "coin-gift-key-0001"},
    )
    assert conflict.status_code == 409

    async def verify_balances() -> None:
        async with factory() as session:
            sender = await session.get(User, sender_id)
            recipient = await session.get(User, recipient_id)
            transactions = int(await session.scalar(
                select(func.count()).select_from(CoinTransaction).where(
                    CoinTransaction.from_user == sender_id,
                    CoinTransaction.idempotency_key == "coin-gift-key-0001",
                )
            ) or 0)
            assert sender.coins == 70
            assert recipient.coins == 30
            assert transactions == 1

    asyncio.run(verify_balances())

    wallet = client.get("/api/coins/wallet", headers=headers)
    assert wallet.status_code == 200
    assert wallet.json()["available_coins"] == 70
    assert wallet.json()["transactions"][0]["direction"] == "outgoing"


def test_v369_live_gift_requires_live_membership_and_records_all_ledgers(client, monkeypatch) -> None:
    monkeypatch.setenv("BEN_LIVE_BROADCASTING_ENABLED", "true")
    get_settings.cache_clear()
    client, factory = client
    sender_id, sender_token = _register(client, "live-gift-sender", "live-gift-sender@example.com")
    creator_id, creator_token = _register(client, "live-gift-creator", "live-gift-creator@example.com")
    sender = {"Authorization": f"Bearer {sender_token}"}
    creator = {"Authorization": f"Bearer {creator_token}"}

    live = client.post(
        "/api/live",
        headers=creator,
        json={"title": "Gift test", "host_peer_id": "gift-host-peer-001"},
    )
    assert live.status_code == 200, live.text
    live_id = live.json()["id"]

    async def grant_balance() -> None:
        async with factory() as session:
            user = await session.get(User, sender_id)
            user.coins = 100
            await session.commit()

    asyncio.run(grant_balance())

    not_joined = client.post(
        f"/api/live/{live_id}/gift",
        headers=sender,
        json={"gift_key": "rose", "quantity": 2, "idempotency_key": "live-gift-request-0001"},
    )
    assert not_joined.status_code == 403
    assert not_joined.json()["code"] == "LIVE_MEMBERSHIP_REQUIRED"

    joined = client.post(
        f"/api/live/{live_id}/join",
        headers=sender,
        json={"peer_id": "gift-viewer-peer-001"},
    )
    assert joined.status_code == 200, joined.text

    payload = {"gift_key": "rose", "quantity": 2, "idempotency_key": "live-gift-request-0001"}
    gift = client.post(f"/api/live/{live_id}/gift", headers=sender, json=payload)
    assert gift.status_code == 200, gift.text
    assert gift.json()["amount"] == 20
    assert gift.json()["quantity"] == 2
    assert gift.json()["sender_balance"] == 80

    replay = client.post(f"/api/live/{live_id}/gift", headers=sender, json=payload)
    assert replay.status_code == 200, replay.text
    assert replay.json()["deduplicated"] is True
    assert replay.json()["sender_balance"] == 80

    async def verify_ledger() -> None:
        async with factory() as session:
            balance = int(await session.scalar(select(User.coins).where(User.id == sender_id)))
            gifts = list(await session.scalars(select(LiveGift).where(LiveGift.sender_id == sender_id)))
            earnings = list(await session.scalars(
                select(CreatorEarningsLedger).where(CreatorEarningsLedger.creator_user_id == creator_id)
            ))
            notices = int(await session.scalar(
                select(func.count()).select_from(Notification).where(
                    Notification.user_id == creator_id,
                    Notification.type == "live_gift",
                )
            ) or 0)
            assert balance == 80
            assert len(gifts) == 1
            assert gifts[0].amount == 20 and gifts[0].quantity == 2
            assert len(earnings) == 1
            assert earnings[0].gross_coin_amount == 20
            assert earnings[0].status == "pending"
            assert notices == 1

    asyncio.run(verify_ledger())

    creator_earnings = client.get("/api/creator/earnings", headers=creator)
    assert creator_earnings.status_code == 200
    assert creator_earnings.json()["gift_count"] == 1
    assert creator_earnings.json()["pending_gift_coins"] == 20
    assert creator_earnings.json()["withdrawable_amount"] == 0
    assert creator_earnings.json()["items"][0]["sender_username"] == "live-gift-sender"


def test_store_purchase_verification_is_disabled_until_provider_is_configured(client) -> None:
    client, _ = client
    _, token = _register(client, "store-buyer", "store-buyer@example.com")
    response = client.post(
        "/api/coins/purchases/verify",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "store": "apple",
            "product_id": "ben_coins_small",
            "transaction_id": "transaction-test-only",
            "verification_data": "not-a-real-receipt",
        },
    )
    assert response.status_code == 503
    assert response.json()["code"] == "IAP_VERIFICATION_NOT_CONFIGURED"
