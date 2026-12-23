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
    database_file = tmp_path / "social-test.sqlite3"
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
    data = response.json()
    return data["user"]["id"], data["token"]


def _create_text_memory(client: TestClient, token: str) -> int:
    from datetime import UTC, datetime

    response = client.post(
        "/api/memories",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "title": "A public memory",
            "body": "Hello BEN World",
            "type": "text",
            "privacy": "public",
            "post_type": "memory",
            "lat": 41.01,
            "lng": 28.97,
            "location_accuracy": 10,
            "location_captured_at": datetime.now(UTC).isoformat(),
        },
    )
    assert response.status_code == 200
    return response.json()["id"]


def test_profile_search_follow_and_privacy(client: TestClient) -> None:
    owner_id, owner_token = _register(client, "social-owner", "social-owner@example.com")
    viewer_id, viewer_token = _register(client, "social-viewer", "social-viewer@example.com")

    profile = client.post(
        "/api/users/profile",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={
            "username": "social-owner-new",
            "bio": "A BEN user",
            "avatar_url": "",
            "bio_font": "default",
            "bio_color": 12307199,
        },
    )
    assert profile.status_code == 200
    assert profile.json()["user"]["username"] == "social-owner-new"

    search = client.get(
        "/api/users",
        params={"q": "social-owner"},
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert search.status_code == 200
    assert len(search.json()) == 1
    assert search.json()[0]["id"] == owner_id

    follow = client.post(
        "/api/follow",
        headers={"Authorization": f"Bearer {viewer_token}"},
        json={"following_id": owner_id},
    )
    assert follow.status_code == 200
    assert follow.json()["active"] is True

    followers = client.get(
        "/api/users/followers",
        params={"user_id": owner_id},
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert followers.status_code == 200
    assert [x["id"] for x in followers.json()] == [viewer_id]

    public_profile = client.get(
        f"/api/users/{owner_id}",
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert public_profile.status_code == 200
    assert public_profile.json()["following_me"] is True

    hidden = client.post(
        "/api/privacy/settings",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={"searchable": False},
    )
    assert hidden.status_code == 200
    hidden_search = client.get(
        "/api/users",
        params={"q": "social-owner-new"},
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert hidden_search.status_code == 200
    assert hidden_search.json() == []


def test_block_removes_follow_and_hides_profile_and_search(client: TestClient) -> None:
    target_id, target_token = _register(client, "blocked-target", "blocked-target@example.com")
    viewer_id, viewer_token = _register(client, "blocker-viewer", "blocker-viewer@example.com")

    followed = client.post(
        "/api/follow",
        headers={"Authorization": f"Bearer {viewer_token}"},
        json={"following_id": target_id},
    )
    assert followed.status_code == 200
    assert followed.json()["active"] is True

    block = client.post(
        f"/api/users/{target_id}/block",
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert block.status_code == 200
    assert block.json()["blocked"] is True

    profile = client.get(f"/api/users/{target_id}", headers={"Authorization": f"Bearer {viewer_token}"})
    assert profile.status_code == 404

    search = client.get("/api/users", params={"q": "blocked-target"}, headers={"Authorization": f"Bearer {viewer_token}"})
    assert search.status_code == 200
    assert search.json() == []

    blocks = client.get("/api/blocks", headers={"Authorization": f"Bearer {viewer_token}"})
    assert blocks.status_code == 200
    assert [x["id"] for x in blocks.json()] == [target_id]

    unblock = client.delete(
        f"/api/users/{target_id}/block",
        headers={"Authorization": f"Bearer {viewer_token}"},
    )
    assert unblock.status_code == 200
    assert unblock.json()["blocked"] is False


def test_comment_reply_like_edit_and_delete(client: TestClient) -> None:
    _, author_token = _register(client, "comment-author", "comment-author@example.com")
    commenter_id, commenter_token = _register(client, "commenter", "commenter@example.com")
    memory_id = _create_text_memory(client, author_token)

    created = client.post(
        "/api/comments",
        headers={"Authorization": f"Bearer {commenter_token}"},
        json={"memory_id": memory_id, "body": "A first comment"},
    )
    assert created.status_code == 200
    comment_id = created.json()["id"]

    reply = client.post(
        "/api/comments",
        headers={"Authorization": f"Bearer {author_token}"},
        json={"memory_id": memory_id, "parent_comment_id": comment_id, "body": "A reply"},
    )
    assert reply.status_code == 200
    reply_id = reply.json()["id"]

    comments = client.get(
        f"/api/memories/{memory_id}/comments",
        headers={"Authorization": f"Bearer {commenter_token}"},
    )
    assert comments.status_code == 200
    assert {item["id"] for item in comments.json()} == {comment_id, reply_id}

    liked = client.post(
        f"/api/comments/{comment_id}/like",
        headers={"Authorization": f"Bearer {author_token}"},
    )
    assert liked.status_code == 200
    assert liked.json()["active"] is True
    assert liked.json()["count"] == 1

    edited = client.post(
        f"/api/comments/{reply_id}/edit",
        headers={"Authorization": f"Bearer {author_token}"},
        json={"body": "Edited reply"},
    )
    assert edited.status_code == 200

    deleted = client.delete(
        f"/api/comments/{comment_id}",
        headers={"Authorization": f"Bearer {commenter_token}"},
    )
    assert deleted.status_code == 200
    after_delete = client.get(
        f"/api/memories/{memory_id}/comments",
        headers={"Authorization": f"Bearer {commenter_token}"},
    )
    assert after_delete.status_code == 200
    assert after_delete.json() == []


def test_report_accepts_existing_content_but_rejects_own_content(client: TestClient) -> None:
    author_id, author_token = _register(client, "report-author", "report-author@example.com")
    reporter_id, reporter_token = _register(client, "reporter", "reporter@example.com")
    memory_id = _create_text_memory(client, author_token)

    report = client.post(
        "/api/reports",
        headers={"Authorization": f"Bearer {reporter_token}"},
        json={
            "target_type": "memory",
            "target_id": memory_id,
            "reason": "spam",
            "details": "This appears to be spam.",
        },
    )
    assert report.status_code == 200
    assert report.json()["report_id"] > 0

    own_report = client.post(
        "/api/reports",
        headers={"Authorization": f"Bearer {author_token}"},
        json={
            "target_type": "memory",
            "target_id": memory_id,
            "reason": "other",
            "details": "",
        },
    )
    assert own_report.status_code == 422
    assert own_report.json()["code"] == "REPORT_OWN_CONTENT"
