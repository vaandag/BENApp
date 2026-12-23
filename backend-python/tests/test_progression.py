from datetime import UTC, datetime
import asyncio

from fastapi.testclient import TestClient
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine
from sqlalchemy.pool import NullPool

from app.database import get_db
from app.main import app
from app.models import Base


def _location():
    return {
        "lat": 41.01,
        "lng": 28.97,
        "location_accuracy": 8,
        "location_captured_at": datetime.now(UTC).isoformat(),
    }


def _register(client: TestClient, username: str, email: str) -> str:
    response = client.post("/api/auth/register", json={
        "username": username,
        "email": email,
        "password": "BEN-safe-password-123",
    })
    assert response.status_code == 200, response.text
    return response.json()["token"]


def test_rank_uses_v369_xp_formula_levels_and_badges(tmp_path) -> None:
    engine = create_async_engine(
        f"sqlite+aiosqlite:///{tmp_path / 'rank-test.sqlite3'}",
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
        with TestClient(app) as client:
            author_token = _register(client, "rank-author", "rank-author@example.com")
            other_token = _register(client, "rank-other", "rank-other@example.com")
            author = {"Authorization": f"Bearer {author_token}"}
            other = {"Authorization": f"Bearer {other_token}"}

            memory = client.post("/api/memories", headers=author, json={
                "title": "Kalıcı anı",
                "body": "Test memory",
                "type": "text",
                "privacy": "private",
                "post_type": "memory",
                **_location(),
            })
            assert memory.status_code == 200, memory.text
            memory_id = memory.json()["id"]

            story = client.post("/api/memories", headers=author, json={
                "title": "İlk story",
                "body": "Story body",
                "type": "text",
                "privacy": "private",
                "post_type": "story",
                **_location(),
            })
            assert story.status_code == 200, story.text

            assert client.post("/api/comments", headers=author, json={
                "memory_id": memory_id,
                "body": "İlk yorum",
            }).status_code == 200
            assert client.post(f"/api/memories/{memory_id}/like", headers=author).status_code == 200
            assert client.post("/api/follow", headers=author, json={
                "following_id": client.get("/api/auth/me", headers=other).json()["user"]["id"],
            }).status_code == 200

            response = client.get("/api/rank", headers=author)
            assert response.status_code == 200, response.text
            result = response.json()
            assert result["xp"] == 170
            assert result["level"] == 1
            assert result["base_xp"] == 0
            assert result["next_xp"] == 500
            assert result["counts"]["memories"] == 1
            assert result["counts"]["stories"] == 1
            assert result["counts"]["comments"] == 1
            assert result["counts"]["likes"] == 1
            assert result["counts"]["following"] == 1
            assert result["xp_breakdown"] == {
                "memories": 100,
                "stories": 40,
                "comments": 15,
                "likes": 5,
                "following": 10,
                "regional_messages": 0,
                "lives": 0,
                "live_chat_messages": 0,
            }
            badge_ids = {item["id"] for item in result["badges"] if item["earned"]}
            assert {"first_memory", "first_story", "first_comment", "explorer_10"} & badge_ids
            assert result["total_badges"] == 12
    finally:
        app.dependency_overrides.clear()
        asyncio.run(engine.dispose())
