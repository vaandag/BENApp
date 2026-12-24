import asyncio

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
    monkeypatch.delenv("BEN_LIVE_BROADCASTING_ENABLED", raising=False)
    get_settings.cache_clear()
    database_file = tmp_path / "connect-test.sqlite3"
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
        get_settings.cache_clear()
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


def test_direct_message_conversation_read_and_notification(client: TestClient) -> None:
    sender_id, sender_token = _register(client, "message-sender", "message-sender@example.com")
    receiver_id, receiver_token = _register(client, "message-receiver", "message-receiver@example.com")
    sender = {"Authorization": f"Bearer {sender_token}"}
    receiver = {"Authorization": f"Bearer {receiver_token}"}

    sent = client.post(
        "/api/messages",
        headers=sender,
        json={"receiver_id": receiver_id, "body": "Hello from BEN"},
    )
    assert sent.status_code == 200
    message_id = sent.json()["id"]

    conversation_list = client.get("/api/messages/conversations", headers=receiver)
    assert conversation_list.status_code == 200
    assert len(conversation_list.json()) == 1
    conversation = conversation_list.json()[0]
    assert conversation["id"] == sender_id
    assert conversation["user_id"] == sender_id
    assert conversation["username"] == "message-sender"
    assert conversation["preview"] == "Hello from BEN"
    assert conversation["sender_id"] == sender_id
    assert conversation["is_read"] is False
    assert conversation["created_at"]
    assert conversation["unread_count"] == 1

    inbox = client.get(
        "/api/messages",
        params={"with_user_id": sender_id},
        headers=receiver,
    )
    assert inbox.status_code == 200
    assert len(inbox.json()) == 1
    assert inbox.json()[0]["id"] == message_id
    assert inbox.json()[0]["body"] == "Hello from BEN"

    unread = client.get("/api/notifications/unread-count", headers=receiver)
    assert unread.status_code == 200
    assert unread.json()["count"] == 1

    feed = client.get("/api/notifications/feed", params={"after_id": 0}, headers=receiver)
    assert feed.status_code == 200
    assert len(feed.json()["items"]) == 1
    notification = feed.json()["items"][0]
    assert notification["type"] == "message"
    assert notification["target_type"] == "user"
    assert notification["target_id"] == sender_id
    assert notification["actor_user_id"] == sender_id

    read = client.post(
        "/api/messages/read",
        headers=receiver,
        json={"with_user_id": sender_id},
    )
    assert read.status_code == 200
    updated_conversations = client.get("/api/messages/conversations", headers=receiver)
    assert updated_conversations.json()[0]["unread_count"] == 0

    changed = client.post(
        f"/api/messages/{message_id}/edit",
        headers=sender,
        json={"body": "Edited message"},
    )
    assert changed.status_code == 200
    current = client.get(
        "/api/messages",
        params={"with_user_id": sender_id},
        headers=receiver,
    )
    assert current.json()[0]["body"] == "Edited message"

    removed = client.delete(f"/api/messages/{message_id}", headers=sender)
    assert removed.status_code == 200
    after_remove = client.get(
        "/api/messages",
        params={"with_user_id": sender_id},
        headers=receiver,
    )
    assert after_remove.status_code == 200
    assert after_remove.json()[0]["body"] == "Bu mesaj silindi"


def test_blocked_users_cannot_message_each_other(client: TestClient) -> None:
    target_id, target_token = _register(client, "message-target", "message-target@example.com")
    blocker_id, blocker_token = _register(client, "message-blocker", "message-blocker@example.com")

    blocked = client.post(
        f"/api/users/{target_id}/block",
        headers={"Authorization": f"Bearer {blocker_token}"},
    )
    assert blocked.status_code == 200

    rejected = client.post(
        "/api/messages",
        headers={"Authorization": f"Bearer {target_token}"},
        json={"receiver_id": blocker_id, "body": "This must not be sent"},
    )
    assert rejected.status_code == 403
    assert rejected.json()["code"] == "USER_BLOCKED"


def test_notification_devices_register_transfer_and_unregister(client: TestClient) -> None:
    _, first_token = _register(client, "device-owner", "device-owner@example.com")
    _, second_token = _register(client, "device-new-owner", "device-new-owner@example.com")
    first_headers = {"Authorization": f"Bearer {first_token}"}
    second_headers = {"Authorization": f"Bearer {second_token}"}
    device_id = "ben-device-0001"

    registered = client.post(
        "/api/notifications/devices/register",
        headers=first_headers,
        json={"device_id": device_id, "platform": "ios", "label": "iPhone"},
    )
    assert registered.status_code == 200
    assert registered.json()["registered"] is True

    transferred = client.post(
        "/api/notifications/devices/register",
        headers=second_headers,
        json={"device_id": device_id, "platform": "android", "label": "Android phone"},
    )
    assert transferred.status_code == 200
    assert transferred.json()["registered"] is True

    old_owner_remove = client.post(
        "/api/notifications/devices/unregister",
        headers=first_headers,
        json={"device_id": device_id},
    )
    assert old_owner_remove.status_code == 200
    assert old_owner_remove.json()["unregistered"] is False

    removed = client.post(
        "/api/notifications/devices/unregister",
        headers=second_headers,
        json={"device_id": device_id},
    )
    assert removed.status_code == 200
    assert removed.json()["unregistered"] is True



def test_live_broadcasting_is_disabled_by_default(client: TestClient) -> None:
    _, token = _register(client, "live-disabled-user", "live-disabled@example.com")
    headers = {"Authorization": f"Bearer {token}"}

    create = client.post(
        "/api/live",
        headers=headers,
        json={"title": "Must stay disabled", "host_peer_id": "peer-disabled-0001"},
    )
    assert create.status_code == 410
    assert create.json()["code"] == "LIVE_FEATURE_DISABLED"

    listing = client.get("/api/live", headers=headers)
    assert listing.status_code == 410
    assert listing.json()["code"] == "LIVE_FEATURE_DISABLED"

    ice = client.get("/api/live/ice-servers", headers=headers)
    assert ice.status_code == 410
    assert ice.json()["code"] == "LIVE_FEATURE_DISABLED"

def test_live_room_peer_signal_ack_and_chat(client: TestClient, monkeypatch) -> None:
    monkeypatch.setenv("BEN_LIVE_BROADCASTING_ENABLED", "true")
    get_settings.cache_clear()
    host_id, host_token = _register(client, "live-host", "live-host@example.com")
    viewer_id, viewer_token = _register(client, "live-viewer", "live-viewer@example.com")
    host = {"Authorization": f"Bearer {host_token}"}
    viewer = {"Authorization": f"Bearer {viewer_token}"}
    host_peer = "peer-host-000001"
    viewer_peer = "peer-viewer-0001"

    created = client.post(
        "/api/live",
        headers=host,
        json={"title": "BEN Live Room", "place": "Istanbul", "host_peer_id": host_peer},
    )
    assert created.status_code == 200
    live_id = created.json()["id"]
    assert created.json()["user_id"] == host_id

    joined = client.post(
        f"/api/live/{live_id}/join",
        headers=viewer,
        json={"peer_id": viewer_peer},
    )
    assert joined.status_code == 200
    assert joined.json()["host_peer_id"] == host_peer

    peer_list = client.get(f"/api/live/{live_id}/peers", headers=host)
    assert peer_list.status_code == 200
    assert [row["peer_id"] for row in peer_list.json()["peers"]] == [viewer_peer]

    heartbeat = client.post(
        f"/api/live/{live_id}/heartbeat",
        headers=viewer,
        json={"peer_id": viewer_peer},
    )
    assert heartbeat.status_code == 200
    assert heartbeat.json()["ok"] is True

    signal = client.post(
        f"/api/live/{live_id}/signal",
        headers=host,
        json={
            "from_peer": host_peer,
            "to_peer": viewer_peer,
            "kind": "offer",
            "payload": {"sdp": "sample-offer"},
        },
    )
    assert signal.status_code == 200

    queue = client.get(
        f"/api/live/{live_id}/signals",
        params={"peer_id": viewer_peer, "ack_mode": "1"},
        headers=viewer,
    )
    assert queue.status_code == 200
    assert queue.json()["ok"] is True
    assert len(queue.json()["signals"]) == 1
    signal_id = queue.json()["signals"][0]["id"]
    assert queue.json()["signals"][0]["payload"]["sdp"] == "sample-offer"

    acked = client.post(
        f"/api/live/{live_id}/signals/ack",
        headers=viewer,
        json={"peer_id": viewer_peer, "signal_ids": [signal_id]},
    )
    assert acked.status_code == 200
    assert acked.json()["acked"] == 1

    empty_queue = client.get(
        f"/api/live/{live_id}/signals",
        params={"peer_id": viewer_peer, "ack_mode": "1"},
        headers=viewer,
    )
    assert empty_queue.json() == {"ok": True, "signals": []}

    sent_chat = client.post(
        f"/api/live/{live_id}/chat",
        headers=viewer,
        json={"body": "Hello live viewers"},
    )
    assert sent_chat.status_code == 200

    chat = client.get(f"/api/live/{live_id}/chat", headers=host)
    assert chat.status_code == 200
    assert len(chat.json()["messages"]) == 1
    assert chat.json()["messages"][0]["body"] == "Hello live viewers"

    left = client.post(
        f"/api/live/{live_id}/leave",
        headers=viewer,
        json={"peer_id": viewer_peer},
    )
    assert left.status_code == 200
    assert left.json()["ok"] is True

    stopped = client.post(f"/api/live/{live_id}/stop", headers=host)
    assert stopped.status_code == 200
    rooms = client.get("/api/live", headers=viewer)
    assert rooms.status_code == 200
    assert all(row["id"] != live_id for row in rooms.json())


def test_live_signal_cannot_be_sent_by_unregistered_peer(client: TestClient, monkeypatch) -> None:
    monkeypatch.setenv("BEN_LIVE_BROADCASTING_ENABLED", "true")
    get_settings.cache_clear()
    _, host_token = _register(client, "unverified-host", "unverified-host@example.com")
    _, viewer_token = _register(client, "unverified-viewer", "unverified-viewer@example.com")
    host = {"Authorization": f"Bearer {host_token}"}
    viewer = {"Authorization": f"Bearer {viewer_token}"}

    created = client.post(
        "/api/live",
        headers=host,
        json={"title": "Private live", "host_peer_id": "peer-host-000099"},
    )
    assert created.status_code == 200
    live_id = created.json()["id"]
    joined = client.post(
        f"/api/live/{live_id}/join",
        headers=viewer,
        json={"peer_id": "peer-viewer-0099"},
    )
    assert joined.status_code == 200

    rejected = client.post(
        f"/api/live/{live_id}/signal",
        headers=viewer,
        json={
            "from_peer": "peer-not-registered",
            "to_peer": "peer-host-000099",
            "kind": "candidate",
            "payload": {"candidate": "x"},
        },
    )
    assert rejected.status_code == 403
    assert rejected.json()["code"] == "LIVE_PEER_FORBIDDEN"
