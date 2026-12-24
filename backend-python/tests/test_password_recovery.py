import asyncio

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.config import get_settings
from app.database import get_db
from app.main import app
from app.models import Base
from app.api.routes import identity as identity_routes


@pytest.fixture
def client(tmp_path):
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{tmp_path / 'password-recovery.sqlite3'}",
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


def _register(client: TestClient) -> tuple[str, str]:
    response = client.post("/api/auth/register", json={
        "username": "recover-user",
        "email": "recover@example.com",
        "password": "BEN-safe-password-123",
    })
    assert response.status_code == 200
    return response.json()["token"], "recover@example.com"


def _configure_mail(monkeypatch, sent: dict[str, str]) -> None:
    settings = get_settings()
    monkeypatch.setattr(settings, "resend_api_key", "re_test_key")
    monkeypatch.setattr(settings, "mail_from", "BEN <no-reply@example.com>")

    async def capture(email: str, code: str, username: str) -> None:
        sent[email] = code

    monkeypatch.setattr(identity_routes, "_send_password_recovery_email", capture)


def test_password_recovery_resets_password_and_revokes_all_sessions(client, monkeypatch) -> None:
    client, _ = client
    old_token, email = _register(client)
    second_session = client.post("/api/auth/login", json={
        "email": email,
        "password": "BEN-safe-password-123",
    }).json()["token"]
    sent: dict[str, str] = {}
    _configure_mail(monkeypatch, sent)

    requested = client.post("/api/auth/password/recovery/request", json={"email": email})
    assert requested.status_code == 200
    assert requested.json() == {"accepted": True}
    assert len(sent[email]) == 8 and sent[email].isdigit()

    completed = client.post("/api/auth/password/recovery/complete", json={
        "email": email,
        "code": sent[email],
        "new_password": "BEN-reset-password-456",
    })
    assert completed.status_code == 200
    assert completed.json() == {"password_reset": True}

    assert client.get("/api/auth/me", headers={"Authorization": f"Bearer {old_token}"}).status_code == 401
    assert client.get("/api/auth/me", headers={"Authorization": f"Bearer {second_session}"}).status_code == 401
    login = client.post("/api/auth/login", json={
        "email": email,
        "password": "BEN-reset-password-456",
    })
    assert login.status_code == 200


def test_password_recovery_is_generic_for_unknown_email_and_caps_attempts(client, monkeypatch) -> None:
    client, _ = client
    _, email = _register(client)
    sent: dict[str, str] = {}
    _configure_mail(monkeypatch, sent)

    unknown = client.post("/api/auth/password/recovery/request", json={"email": "nobody@example.com"})
    assert unknown.status_code == 200
    assert unknown.json() == {"accepted": True}
    assert "nobody@example.com" not in sent

    client.post("/api/auth/password/recovery/request", json={"email": email})
    for _ in range(5):
        failed = client.post("/api/auth/password/recovery/complete", json={
            "email": email,
            "code": "00000000" if sent[email] != "00000000" else "11111111",
            "new_password": "BEN-reset-password-456",
        })
        assert failed.status_code == 422
        assert failed.json()["code"] == "INVALID_PASSWORD_RECOVERY"

    locked = client.post("/api/auth/password/recovery/complete", json={
        "email": email,
        "code": sent[email],
        "new_password": "BEN-reset-password-456",
    })
    assert locked.status_code == 422
    assert locked.json()["code"] == "INVALID_PASSWORD_RECOVERY"


def test_password_recovery_fails_closed_without_resend_configuration(client, monkeypatch) -> None:
    client, _ = client
    _, email = _register(client)
    settings = get_settings()
    monkeypatch.setattr(settings, "resend_api_key", None)
    monkeypatch.setattr(settings, "mail_from", None)
    existing = client.post("/api/auth/password/recovery/request", json={"email": email})
    missing = client.post("/api/auth/password/recovery/request", json={"email": "unknown@example.com"})
    assert existing.status_code == missing.status_code == 503
    assert existing.json()["code"] == missing.json()["code"] == "PASSWORD_RECOVERY_UNAVAILABLE"
