import asyncio

import pytest
from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.database import get_db
from app.main import app
from app.models import Base


@pytest.fixture
def client(tmp_path):
    database_file = tmp_path / "identity-test.sqlite3"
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
        asyncio.run(engine.dispose())


def test_register_login_me_and_logout(client: TestClient) -> None:
    registration = client.post(
        "/api/auth/register",
        json={
            "username": "ben-user",
            "email": "Ben.User@example.com",
            "password": "BEN-safe-password-123",
        },
    )
    assert registration.status_code == 200
    registered = registration.json()
    assert registered["ok"] is True
    assert registered["user"]["email"] == "ben.user@example.com"
    token = registered["token"]

    profile = client.get("/api/auth/me", headers={"Authorization": f"Bearer {token}"})
    assert profile.status_code == 200
    assert profile.json()["user"]["username"] == "ben-user"
    assert profile.json()["user"]["created_at"]

    logout = client.post("/api/auth/logout", headers={"Authorization": f"Bearer {token}"})
    assert logout.status_code == 200
    assert logout.json()["ok"] is True

    expired = client.get("/api/auth/me", headers={"Authorization": f"Bearer {token}"})
    assert expired.status_code == 401
    assert expired.json()["code"] == "SESSION_EXPIRED"


def test_login_verifies_password_and_returns_compatible_user(client: TestClient) -> None:
    client.post(
        "/api/auth/register",
        json={
            "username": "ben-user-2",
            "email": "second@example.com",
            "password": "BEN-safe-password-123",
        },
    )
    response = client.post(
        "/api/auth/login",
        json={"email": "SECOND@example.com", "password": "BEN-safe-password-123"},
    )
    assert response.status_code == 200
    payload = response.json()
    assert payload["ok"] is True
    assert payload["user"]["username"] == "ben-user-2"
    assert payload["token"]


def test_password_change_keeps_current_session_and_revokes_others(client: TestClient) -> None:
    registered = client.post(
        "/api/auth/register",
        json={
            "username": "ben-user-3",
            "email": "third@example.com",
            "password": "BEN-safe-password-123",
        },
    ).json()
    first_token = registered["token"]
    second_token = client.post(
        "/api/auth/login",
        json={"email": "third@example.com", "password": "BEN-safe-password-123"},
    ).json()["token"]

    changed = client.post(
        "/api/account/password",
        headers={"Authorization": f"Bearer {first_token}"},
        json={
            "current_password": "BEN-safe-password-123",
            "new_password": "BEN-new-password-456",
        },
    )
    assert changed.status_code == 200
    assert changed.json()["password_changed"] is True
    assert changed.json()["other_sessions_revoked"] >= 1

    current_session = client.get("/api/auth/me", headers={"Authorization": f"Bearer {first_token}"})
    revoked_session = client.get("/api/auth/me", headers={"Authorization": f"Bearer {second_token}"})
    assert current_session.status_code == 200
    assert revoked_session.status_code == 401

    new_login = client.post(
        "/api/auth/login",
        json={"email": "third@example.com", "password": "BEN-new-password-456"},
    )
    assert new_login.status_code == 200


def test_duplicate_registration_is_rejected(client: TestClient) -> None:
    payload = {
        "username": "ben-user-4",
        "email": "fourth@example.com",
        "password": "BEN-safe-password-123",
    }
    assert client.post("/api/auth/register", json=payload).status_code == 200
    duplicate = client.post("/api/auth/register", json=payload)
    assert duplicate.status_code == 409
    assert duplicate.json()["code"] == "ACCOUNT_EXISTS"


def test_registration_rejects_password_shorter_than_policy(client: TestClient) -> None:
    response = client.post(
        "/api/auth/register",
        json={"username": "ben-user-5", "email": "fifth@example.com", "password": "short"},
    )
    assert response.status_code == 422
    assert response.json()["code"] == "VALIDATION_ERROR"

LEGACY_AUTH_USER_FIELDS = {
    "id",
    "username",
    "email",
    "xp",
    "coins",
    "bio",
    "avatar_url",
    "bio_font",
    "bio_color",
}


def test_auth_user_payloads_match_legacy_php_field_contract(client: TestClient) -> None:
    registration = client.post(
        "/api/auth/register",
        json={
            "username": "contract-user",
            "email": "Contract.User@example.com",
            "password": "BEN-safe-password-123",
        },
    )
    assert registration.status_code == 200
    registered = registration.json()
    assert set(registered["user"]) == LEGACY_AUTH_USER_FIELDS
    assert isinstance(registered["token"], str) and registered["token"]

    token = registered["token"]
    profile = client.get(
        "/api/auth/me",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert profile.status_code == 200
    profile_user = profile.json()["user"]
    assert set(profile_user) == LEGACY_AUTH_USER_FIELDS | {"created_at"}
    assert isinstance(profile_user["created_at"], str) and profile_user["created_at"]

    login = client.post(
        "/api/auth/login",
        json={
            "email": "contract.user@example.com",
            "password": "BEN-safe-password-123",
        },
    )
    assert login.status_code == 200
    logged_in = login.json()
    assert set(logged_in["user"]) == LEGACY_AUTH_USER_FIELDS
    assert isinstance(logged_in["token"], str) and logged_in["token"]

