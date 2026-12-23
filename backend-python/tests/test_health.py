from fastapi.testclient import TestClient

from app.api.routes import health
from app.main import app

client = TestClient(app)


def test_liveness_does_not_require_database() -> None:
    response = client.get("/api/v2/health/live")

    assert response.status_code == 200
    assert response.json()["ok"] is True
    assert response.json()["status"] == "alive"


def test_readiness_fails_closed_when_database_is_unavailable(monkeypatch) -> None:
    async def unavailable() -> bool:
        return False

    monkeypatch.setattr(health, "database_is_ready", unavailable)
    response = client.get("/api/v2/health/ready")

    assert response.status_code == 503
    assert response.json()["detail"]["status"] == "not_ready"


def test_readiness_succeeds_when_database_is_available(monkeypatch) -> None:
    async def available() -> bool:
        return True

    monkeypatch.setattr(health, "database_is_ready", available)
    response = client.get("/api/v2/health/ready")

    assert response.status_code == 200
    assert response.json() == {"ok": True, "status": "ready"}
