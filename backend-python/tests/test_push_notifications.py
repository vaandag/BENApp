import asyncio
from datetime import UTC, datetime

import pytest
from cryptography.fernet import Fernet
from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base
from app.models.connect import Notification, NotificationDevice, NotificationPushDelivery
from app.models.social import UserBlock
from app.services import push_dispatch
from app.services.push_notifications import (
    PushConfigurationError,
    PushDeliveryError,
    decrypt_push_token,
    send_push_notification,
    _fcm_error_has_unregistered_token,
)
from app.services import push_notifications


@pytest.fixture
def push_client(tmp_path, monkeypatch):
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{tmp_path / 'push-notifications.sqlite3'}",
        poolclass=NullPool,
    )
    factory = async_sessionmaker(engine, expire_on_commit=False, autoflush=False)

    async def create_schema() -> None:
        async with engine.begin() as connection:
            await connection.run_sync(Base.metadata.create_all)

    asyncio.run(create_schema())
    settings = get_settings()
    monkeypatch.setattr(settings, "push_token_encryption_key", Fernet.generate_key().decode())
    monkeypatch.setattr(settings, "admin_user_ids", "")

    async def override_get_db():
        async with factory() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as client:
            yield client, factory, settings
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
    assert response.status_code == 200, response.text
    payload = response.json()
    return payload["user"]["id"], payload["token"]


def test_push_device_registration_encrypts_token_and_unregistration_clears_it(push_client):
    client, factory, settings = push_client
    user_id, token = _register(client, "push-device-owner", "push-device-owner@example.com")
    raw_push_token = "fcm:device-token-very-secret-123"
    response = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "device_id": "ben-push-device-0001",
            "platform": "android",
            "label": "Android phone",
            "push_provider": "fcm",
            "push_token": raw_push_token,
        },
    )
    assert response.status_code == 200, response.text
    assert response.json()["push_enabled"] is True

    async def inspect_device():
        async with factory() as db:
            device = await db.scalar(
                select(NotificationDevice).where(
                    NotificationDevice.device_id == "ben-push-device-0001"
                )
            )
            assert device is not None
            assert device.user_id == user_id
            assert device.push_provider == "fcm"
            assert device.push_token_hash
            assert device.push_token_hash != raw_push_token
            assert raw_push_token not in (device.push_token_encrypted or "")
            assert decrypt_push_token(device.push_token_encrypted) == raw_push_token

    asyncio.run(inspect_device())

    removed = client.post(
        "/api/notifications/devices/unregister",
        headers={"Authorization": f"Bearer {token}"},
        json={"device_id": "ben-push-device-0001"},
    )
    assert removed.status_code == 200
    assert removed.json()["unregistered"] is True

    async def verify_cleared():
        async with factory() as db:
            device = await db.scalar(
                select(NotificationDevice).where(
                    NotificationDevice.device_id == "ben-push-device-0001"
                )
            )
            assert device is not None
            assert device.enabled is False
            assert device.push_provider is None
            assert device.push_token_hash is None
            assert device.push_token_encrypted is None

    asyncio.run(verify_cleared())


def test_push_registration_fails_closed_without_encryption_key(push_client, monkeypatch):
    client, factory, settings = push_client
    _, token = _register(client, "push-no-key", "push-no-key@example.com")
    monkeypatch.setattr(settings, "push_token_encryption_key", None)
    response = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "device_id": "ben-push-device-0002",
            "platform": "ios",
            "push_provider": "apns",
            "push_token": "a" * 64,
        },
    )
    assert response.status_code == 503
    assert response.json()["code"] == "PUSH_TOKEN_ENCRYPTION_UNAVAILABLE"

    async def no_device_created():
        async with factory() as db:
            device = await db.scalar(
                select(NotificationDevice).where(
                    NotificationDevice.device_id == "ben-push-device-0002"
                )
            )
            assert device is None

    asyncio.run(no_device_created())


def test_push_dispatch_records_provider_receipt_and_never_stores_plaintext(
    push_client,
    monkeypatch,
):
    client, factory, _settings = push_client
    user_id, token = _register(client, "push-delivery-owner", "push-delivery-owner@example.com")
    raw_push_token = "fcm:delivery-device-token"
    registered = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "device_id": "ben-push-delivery-0001",
            "platform": "android",
            "push_provider": "fcm",
            "push_token": raw_push_token,
        },
    )
    assert registered.status_code == 200, registered.text

    async def create_notification():
        async with factory() as db:
            notification = Notification(
                user_id=user_id,
                type="message",
                text="Yeni bir BEN mesajın var.",
                is_read=False,
                target_type="user",
                target_id=user_id,
                created_at=datetime.now(UTC),
            )
            db.add(notification)
            await db.commit()
            return notification.id

    notification_id = asyncio.run(create_notification())
    sent: list[tuple[str, int]] = []

    async def fake_send(provider, push_token, notification, **_kwargs):
        sent.append((provider, notification.id))
        assert push_token == raw_push_token
        return "projects/ben-test/messages/123456"

    monkeypatch.setattr(push_dispatch, "send_push_notification", fake_send)
    async def dispatch():
        async with factory() as db:
            return await push_dispatch.dispatch_pending_push_notifications(db, limit=20)

    result = asyncio.run(dispatch())
    assert result == {
        "queued": 1,
        "processed": 1,
        "accepted": 1,
        "failed": 0,
        "skipped": 0,
        "deferred": 0,
    }
    assert sent == [("fcm", notification_id)]

    async def verify_delivery():
        async with factory() as db:
            delivery = await db.scalar(
                select(NotificationPushDelivery).where(
                    NotificationPushDelivery.notification_id == notification_id
                )
            )
            assert delivery is not None
            assert delivery.provider == "fcm"
            assert delivery.status == "accepted"
            assert delivery.provider_message_id == "projects/ben-test/messages/123456"
            assert delivery.accepted_at is not None
            assert delivery.attempts == 1
            device = await db.scalar(
                select(NotificationDevice).where(
                    NotificationDevice.device_id == "ben-push-delivery-0001"
                )
            )
            assert device is not None
            assert raw_push_token not in (device.push_token_encrypted or "")

    asyncio.run(verify_delivery())

    _settings.admin_user_ids = str(user_id)
    history = client.get(
        "/api/admin/notifications/push-deliveries",
        params={"status": "accepted"},
        headers={"Authorization": f"Bearer {token}"},
    )
    assert history.status_code == 200, history.text
    assert len(history.json()["items"]) == 1
    item = history.json()["items"][0]
    assert item["notification_id"] == notification_id
    assert item["provider"] == "fcm"
    assert item["status"] == "accepted"
    assert item["provider_message_id"] == "projects/ben-test/messages/123456"
    assert "push_token" not in item
    assert "push_token_hash" not in item
    assert "push_token_encrypted" not in item

    _other_id, other_token = _register(
        client,
        "push-delivery-non-admin",
        "push-delivery-non-admin@example.com",
    )
    forbidden = client.get(
        "/api/admin/notifications/push-deliveries",
        headers={"Authorization": f"Bearer {other_token}"},
    )
    assert forbidden.status_code == 403


def test_invalid_provider_token_disables_device_and_records_failure(
    push_client,
    monkeypatch,
):
    client, factory, _settings = push_client
    user_id, token = _register(client, "push-invalid-owner", "push-invalid-owner@example.com")
    response = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "device_id": "ben-push-invalid-0001",
            "platform": "android",
            "push_provider": "fcm",
            "push_token": "fcm:invalid-device-token",
        },
    )
    assert response.status_code == 200, response.text

    async def create_notification():
        async with factory() as db:
            row = Notification(
                user_id=user_id,
                type="announcement",
                text="BEN duyurusu",
                created_at=datetime.now(UTC),
            )
            db.add(row)
            await db.commit()
            return row.id

    notification_id = asyncio.run(create_notification())

    async def invalid_send(_provider, _token, _notification, **_kwargs):
        raise PushDeliveryError("fcm_http_404", invalid_token=True, retryable=False)

    monkeypatch.setattr(push_dispatch, "send_push_notification", invalid_send)

    async def dispatch():
        async with factory() as db:
            return await push_dispatch.dispatch_pending_push_notifications(db, limit=10)

    result = asyncio.run(dispatch())
    assert result["failed"] == 1
    assert result["accepted"] == 0

    async def verify_disabled():
        async with factory() as db:
            delivery = await db.scalar(
                select(NotificationPushDelivery).where(
                    NotificationPushDelivery.notification_id == notification_id
                )
            )
            device = await db.scalar(
                select(NotificationDevice).where(
                    NotificationDevice.device_id == "ben-push-invalid-0001"
                )
            )
            assert delivery is not None and delivery.status == "failed"
            assert device is not None and device.enabled is False
            assert device.push_token_encrypted is None
            assert device.push_token_hash is None

    asyncio.run(verify_disabled())


def test_push_transport_fails_closed_when_provider_credentials_are_missing(
    push_client,
    monkeypatch,
):
    _client, _factory, settings = push_client
    monkeypatch.setattr(settings, "fcm_service_account_json", None)
    notification = Notification(
        id=99,
        user_id=1,
        type="message",
        text="Yeni mesaj",
        is_read=False,
    )
    with pytest.raises(PushConfigurationError, match="fcm_service_account_not_configured"):
        asyncio.run(send_push_notification("fcm", "fcm:test-token", notification))



def test_blocked_and_read_notifications_are_not_enqueued_for_push(push_client, monkeypatch):
    client, factory, _settings = push_client
    recipient_id, recipient_token = _register(
        client,
        "push-privacy-recipient",
        "push-privacy-recipient@example.com",
    )
    actor_id, _actor_token = _register(
        client,
        "push-privacy-actor",
        "push-privacy-actor@example.com",
    )
    registered = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {recipient_token}"},
        json={
            "device_id": "ben-push-privacy-0001",
            "platform": "android",
            "push_provider": "fcm",
            "push_token": "fcm:privacy-device-token",
        },
    )
    assert registered.status_code == 200, registered.text

    async def create_notifications():
        async with factory() as db:
            db.add(Notification(
                user_id=recipient_id,
                actor_user_id=actor_id,
                type="message",
                text="Blocked actor notification",
                is_read=False,
                created_at=datetime.now(UTC),
            ))
            db.add(Notification(
                user_id=recipient_id,
                actor_user_id=None,
                type="announcement",
                text="Already read announcement",
                is_read=True,
                created_at=datetime.now(UTC),
            ))
            db.add(UserBlock(blocker_id=recipient_id, blocked_id=actor_id))
            await db.commit()

    asyncio.run(create_notifications())
    sent: list[int] = []

    async def fake_send(_provider, _token, notification, **_kwargs):
        sent.append(notification.id)
        return "unexpected-message-id"

    monkeypatch.setattr(push_dispatch, "send_push_notification", fake_send)

    async def dispatch():
        async with factory() as db:
            return await push_dispatch.dispatch_pending_push_notifications(db, limit=20)

    result = asyncio.run(dispatch())
    assert result["queued"] == 0
    assert result["processed"] == 0
    assert sent == []


def test_push_dispatch_rechecks_block_relationship_after_queueing(push_client, monkeypatch):
    client, factory, _settings = push_client
    recipient_id, recipient_token = _register(
        client,
        "push-late-block-recipient",
        "push-late-block-recipient@example.com",
    )
    actor_id, _actor_token = _register(
        client,
        "push-late-block-actor",
        "push-late-block-actor@example.com",
    )
    registered = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {recipient_token}"},
        json={
            "device_id": "ben-push-late-block-0001",
            "platform": "android",
            "push_provider": "fcm",
            "push_token": "fcm:late-block-device-token",
        },
    )
    assert registered.status_code == 200, registered.text

    async def queue_notification():
        async with factory() as db:
            db.add(Notification(
                user_id=recipient_id,
                actor_user_id=actor_id,
                type="message",
                text="Notification queued before block",
                is_read=False,
                created_at=datetime.now(UTC),
            ))
            await db.flush()
            queued = await push_dispatch._enqueue_recent_notifications(db, limit=100)
            await db.commit()
            return queued

    assert asyncio.run(queue_notification()) == 1

    async def block_actor():
        async with factory() as db:
            db.add(UserBlock(blocker_id=recipient_id, blocked_id=actor_id))
            await db.commit()

    asyncio.run(block_actor())
    sent: list[int] = []

    async def fake_send(_provider, _token, notification):
        sent.append(notification.id)
        return "unexpected-message-id"

    monkeypatch.setattr(push_dispatch, "send_push_notification", fake_send)

    async def dispatch():
        async with factory() as db:
            return await push_dispatch.dispatch_pending_push_notifications(db, limit=20)

    result = asyncio.run(dispatch())
    assert result["queued"] == 0
    assert result["processed"] == 1
    assert result["skipped"] == 1
    assert result["accepted"] == 0
    assert sent == []

    async def verify_skipped():
        async with factory() as db:
            delivery = await db.scalar(select(NotificationPushDelivery))
            assert delivery is not None
            assert delivery.status == "skipped"
            assert delivery.last_error == "blocked_user_pair"

    asyncio.run(verify_skipped())



def test_fcm_only_marks_explicit_unregistered_tokens_as_invalid():
    assert _fcm_error_has_unregistered_token({
        "error": {
            "status": "NOT_FOUND",
            "details": [
                {
                    "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError",
                    "errorCode": "UNREGISTERED",
                }
            ],
        }
    })
    assert _fcm_error_has_unregistered_token({
        "error": {"status": "UNREGISTERED", "message": "Token is no longer valid."}
    })
    assert not _fcm_error_has_unregistered_token({
        "error": {"status": "NOT_FOUND", "message": "Requested entity was not found."}
    })
    assert not _fcm_error_has_unregistered_token({"message": "generic 404"})



def test_pending_push_is_cancelled_when_device_changes_accounts(push_client, monkeypatch):
    client, factory, _settings = push_client
    first_user_id, first_token = _register(
        client,
        "push-account-owner",
        "push-account-owner@example.com",
    )
    _second_user_id, second_token = _register(
        client,
        "push-account-switch",
        "push-account-switch@example.com",
    )
    device_id = "ben-push-account-switch-0001"
    registered = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {first_token}"},
        json={
            "device_id": device_id,
            "platform": "android",
            "push_provider": "fcm",
            "push_token": "fcm:account-switch-device-token",
        },
    )
    assert registered.status_code == 200, registered.text

    async def queue_first_users_notification():
        async with factory() as db:
            db.add(Notification(
                user_id=first_user_id,
                type="message",
                text="Private notification for the first account",
                is_read=False,
                created_at=datetime.now(UTC),
            ))
            await db.flush()
            queued = await push_dispatch._enqueue_recent_notifications(db, limit=100)
            await db.commit()
            return queued

    assert asyncio.run(queue_first_users_notification()) == 1

    # The same installation signs out and registers under a different account.
    switched = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {second_token}"},
        json={"device_id": device_id, "platform": "android"},
    )
    assert switched.status_code == 200, switched.text

    sent: list[int] = []

    async def fake_send(_provider, _token, notification):
        sent.append(notification.id)
        return "unexpected-message-id"

    monkeypatch.setattr(push_dispatch, "send_push_notification", fake_send)

    async def dispatch():
        async with factory() as db:
            return await push_dispatch.dispatch_pending_push_notifications(db, limit=20)

    result = asyncio.run(dispatch())
    assert result["processed"] == 0
    assert result["accepted"] == 0
    assert sent == []

    async def verify_cancelled():
        async with factory() as db:
            delivery = await db.scalar(select(NotificationPushDelivery))
            device = await db.scalar(
                select(NotificationDevice).where(NotificationDevice.device_id == device_id)
            )
            assert delivery is not None
            assert delivery.status == "skipped"
            assert delivery.last_error == "device_account_changed"
            assert device is not None
            assert device.user_id == _second_user_id

    asyncio.run(verify_cancelled())



def test_concurrent_push_enqueues_create_only_one_delivery(push_client):
    client, factory, _settings = push_client
    user_id, token = _register(
        client,
        "push-concurrent-owner",
        "push-concurrent-owner@example.com",
    )
    registered = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "device_id": "ben-push-concurrent-0001",
            "platform": "android",
            "push_provider": "fcm",
            "push_token": "fcm:concurrent-device-token",
        },
    )
    assert registered.status_code == 200, registered.text

    async def create_notification():
        async with factory() as db:
            db.add(Notification(
                user_id=user_id,
                type="announcement",
                text="Concurrent queue test",
                is_read=False,
                created_at=datetime.now(UTC),
            ))
            await db.commit()

    asyncio.run(create_notification())

    async def enqueue_in_separate_session():
        async with factory() as db:
            queued = await push_dispatch._enqueue_recent_notifications(db, limit=100)
            await db.commit()
            return queued

    async def enqueue_concurrently():
        return await asyncio.gather(
            enqueue_in_separate_session(),
            enqueue_in_separate_session(),
        )

    results = asyncio.run(enqueue_concurrently())
    assert sum(results) == 1

    async def verify_single_delivery():
        async with factory() as db:
            deliveries = (await db.scalars(select(NotificationPushDelivery))).all()
            assert len(deliveries) == 1
            assert deliveries[0].status == "pending"

    asyncio.run(verify_single_delivery())



def test_push_configuration_errors_defer_without_burning_attempts(push_client, monkeypatch):
    client, factory, _settings = push_client
    user_id, token = _register(
        client,
        "push-config-deferred",
        "push-config-deferred@example.com",
    )
    registered = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "device_id": "ben-push-config-defer-0001",
            "platform": "android",
            "push_provider": "fcm",
            "push_token": "fcm:config-defer-device-token",
        },
    )
    assert registered.status_code == 200, registered.text

    async def create_notification():
        async with factory() as db:
            db.add(Notification(
                user_id=user_id,
                type="announcement",
                text="Config defer test",
                is_read=False,
                created_at=datetime.now(UTC),
            ))
            await db.commit()

    asyncio.run(create_notification())

    async def configuration_rejected(_provider, _token, _notification, **_kwargs):
        raise PushConfigurationError("fcm_provider_credentials_rejected")

    monkeypatch.setattr(push_dispatch, "send_push_notification", configuration_rejected)

    async def dispatch():
        async with factory() as db:
            return await push_dispatch.dispatch_pending_push_notifications(db, limit=20)

    result = asyncio.run(dispatch())
    assert result["deferred"] == 1
    assert result["failed"] == 0
    assert result["accepted"] == 0

    async def verify_deferred():
        async with factory() as db:
            delivery = await db.scalar(select(NotificationPushDelivery))
            assert delivery is not None
            assert delivery.status == "pending"
            assert delivery.attempts == 0
            assert delivery.last_error == "fcm_provider_credentials_rejected"

    asyncio.run(verify_deferred())



def test_fcm_registration_token_is_encrypted_and_typed(push_client):
    client, factory, _settings = push_client
    user_id, token = _register(
        client,
        "push-fcm-token-owner",
        "push-fcm-token-owner@example.com",
    )
    fcm_token = "fcm:opaque-registration-token-123456789"
    response = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "device_id": "ben-fcm-token-device-0001",
            "platform": "ios",
            "push_provider": "fcm",
            "push_token": fcm_token,
            "push_token_type": "fcm_token",
        },
    )
    assert response.status_code == 200, response.text
    assert response.json()["push_enabled"] is True

    async def inspect_device():
        async with factory() as db:
            device = await db.scalar(
                select(NotificationDevice).where(
                    NotificationDevice.device_id == "ben-fcm-token-device-0001"
                )
            )
            assert device is not None
            assert device.user_id == user_id
            assert device.push_provider == "fcm"
            assert device.push_token_type == "fcm_token"
            assert device.push_token_hash == push_notifications.push_token_digest(fcm_token)
            assert fcm_token not in (device.push_token_encrypted or "")
            assert decrypt_push_token(device.push_token_encrypted) == fcm_token

    asyncio.run(inspect_device())


def test_fcm_http_v1_uses_registration_token_target(push_client, monkeypatch):
    _client, _factory, _settings = push_client
    captured: dict[str, object] = {}

    class FakeResponse:
        status_code = 200
        headers = {}

        @staticmethod
        def json():
            return {"name": "projects/ben-test/messages/fcm-token"}

    class FakeAsyncClient:
        def __init__(self, **_kwargs):
            pass

        async def __aenter__(self):
            return self

        async def __aexit__(self, *_args):
            return False

        async def post(self, url, *, headers, json):
            captured.update({"url": url, "headers": headers, "json": json})
            return FakeResponse()

    async def fake_access_token():
        return "test-access-token", "ben-test"

    monkeypatch.setattr(push_notifications, "_fcm_access_token", fake_access_token)
    monkeypatch.setattr(push_notifications.httpx, "AsyncClient", FakeAsyncClient)
    notification = Notification(
        id=777,
        user_id=7,
        type="message",
        text="FCM token test",
        is_read=False,
        target_type="message",
        target_id=22,
    )
    result = asyncio.run(
        send_push_notification(
            "fcm",
            "fcm:registration-token",
            notification,
            token_type="fcm_token",
        )
    )
    assert result == "projects/ben-test/messages/fcm-token"
    message = captured["json"]["message"]
    assert message["token"] == "fcm:registration-token"
    assert "fid" not in message



def test_firebase_installation_id_is_encrypted_and_typed(push_client):
    client, factory, _settings = push_client
    user_id, token = _register(
        client,
        "push-fid-owner",
        "push-fid-owner@example.com",
    )
    fid = "opaque-firebase-installation-id-123456"
    response = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "device_id": "ben-fid-device-0001",
            "platform": "android",
            "push_provider": "fcm",
            "push_fid": fid,
        },
    )
    assert response.status_code == 200, response.text
    assert response.json()["push_enabled"] is True

    async def inspect_device():
        async with factory() as db:
            device = await db.scalar(
                select(NotificationDevice).where(
                    NotificationDevice.device_id == "ben-fid-device-0001"
                )
            )
            assert device is not None
            assert device.user_id == user_id
            assert device.push_provider == "fcm"
            assert device.push_token_type == "fcm_fid"
            assert device.push_token_hash == push_notifications.push_token_digest(fid)
            assert fid not in (device.push_token_encrypted or "")
            assert decrypt_push_token(device.push_token_encrypted) == fid

    asyncio.run(inspect_device())


def test_fcm_http_v1_uses_fid_target(push_client, monkeypatch):
    _client, _factory, _settings = push_client
    captured: dict[str, object] = {}

    class FakeResponse:
        status_code = 200
        headers = {}

        @staticmethod
        def json():
            return {"name": "projects/ben-test/messages/fid-target"}

    class FakeAsyncClient:
        def __init__(self, **_kwargs):
            pass

        async def __aenter__(self):
            return self

        async def __aexit__(self, *_args):
            return False

        async def post(self, url, *, headers, json):
            captured.update({"url": url, "headers": headers, "json": json})
            return FakeResponse()

    async def fake_access_token():
        return "test-access-token", "ben-test"

    monkeypatch.setattr(push_notifications, "_fcm_access_token", fake_access_token)
    monkeypatch.setattr(push_notifications.httpx, "AsyncClient", FakeAsyncClient)
    notification = Notification(
        id=778,
        user_id=7,
        type="message",
        text="FCM FID test",
        is_read=False,
        target_type="message",
        target_id=23,
    )
    result = asyncio.run(
        send_push_notification(
            "fcm",
            "opaque-firebase-installation-id",
            notification,
            token_type="fcm_fid",
        )
    )
    assert result == "projects/ben-test/messages/fid-target"
    message = captured["json"]["message"]
    assert message["fid"] == "opaque-firebase-installation-id"
    assert "token" not in message


def test_push_registration_rejects_multiple_targets(push_client):
    client, _factory, _settings = push_client
    _, token = _register(
        client,
        "push-multiple-targets",
        "push-multiple-targets@example.com",
    )
    response = client.post(
        "/api/notifications/devices/register",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "device_id": "ben-multiple-targets-0001",
            "platform": "android",
            "push_provider": "fcm",
            "push_fid": "opaque-fid",
            "push_token": "legacy-token",
        },
    )
    assert response.status_code == 422
    assert response.json()["code"] == "MULTIPLE_PUSH_TARGETS"
