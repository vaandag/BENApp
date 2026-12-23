from fastapi.testclient import TestClient

from app.main import app


def test_python_api_exposes_the_required_legacy_route_families() -> None:
    paths = set(app.openapi()["paths"])

    required_paths = {
        "/api/auth/register",
        "/api/auth/login",
        "/api/auth/me",
        "/api/auth/logout",
        "/api/account/password",
        "/api/account/delete",
        "/api/account/deletion/request",
        "/api/account/deletion/confirm",
        "/api/auth/password/recovery/request",
        "/api/auth/password/recovery/complete",
        "/api/memories",
        "/api/collections",
        "/api/collections/import",
        "/api/memories/map",
        "/api/memories/map-density",
        "/api/users",
        "/api/users/profile",
        "/api/follow",
        "/api/comments",
        "/api/blocks",
        "/api/users/{target_id}/block",
        "/api/privacy/settings",
        "/api/reports",
        "/api/messages",
        "/api/messages/conversations",
        "/api/messages/read",
        "/api/notifications",
        "/api/admin/users",
        "/api/admin/notifications",
        "/api/admin/status",
        "/api/admin/reports",
        "/api/admin/reports/{report_id}/resolve",
        "/api/admin/media-moderation",
        "/api/admin/media-moderation/{filename}/preview",
        "/api/admin/media-moderation/{filename}/resolve",
        "/api/notifications/feed",
        "/api/notifications/unread-count",
        "/api/live",
        "/api/live/ice-servers",
        "/api/uploads/media",
        "/api/uploads/avatar",
        "/api/map/ads",
        "/api/world/events",
        "/api/clans",
        "/api/clans/{clan_id}",
        "/api/clans/{clan_id}/join",
        "/api/clans/{clan_id}/leave",
        "/api/clans/{clan_id}/close",
        "/api/clans/{clan_id}/messages",
        "/api/clans/{clan_id}/requests",
        "/api/clans/{clan_id}/requests/{target_user_id}",
        "/api/clans/{clan_id}/members/{target_user_id}/role",
        "/api/clans/{clan_id}/members/{target_user_id}/remove",
        "/api/clans/{clan_id}/activities",
        "/api/clans/{clan_id}/events",
        "/api/clans/{clan_id}/events/{event_id}/rsvp",
        "/api/clans/{clan_id}/events/{event_id}/cancel",
        "/api/clans/{clan_id}/events/{event_id}/attendance",
        "/api/clans/{clan_id}/missions",
        "/api/clans/{clan_id}/missions/{mission_id}/contribute",
        "/api/clans/{clan_id}/missions/{mission_id}/cancel",
        "/api/map/clan-events",
        "/api/world/events/{event_id}/edit",
        "/api/world/events/{event_id}/report",
        "/api/world/featured-places",
        "/api/map/featured-places",
        "/api/admin/map/featured-places",
        "/api/admin/map/featured-places/{place_id}/status",
        "/api/admin/map-ads",
        "/api/coins/wallet",
        "/api/coins/gift",
        "/api/coins/products",
        "/api/coins/purchases/verify",
        "/api/progression",
        "/api/rank",
        "/api/regions/resolve",
        "/api/regional/rooms",
        "/api/places/search",
        "/api/regional/messages",
    }

    missing = sorted(required_paths - paths)
    assert not missing, f"Missing Python API routes: {missing}"
    assert not any(path.startswith("/api/v2") for path in paths)


def test_health_endpoint_keeps_the_legacy_api_root() -> None:
    with TestClient(app) as client:
        response = client.get("/api/health/live")
    assert response.status_code == 200
    assert response.json()["ok"] is True
