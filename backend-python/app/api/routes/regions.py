import math
import re
import unicodedata
from datetime import UTC, datetime, timedelta
from typing import Any

import httpx
from fastapi import APIRouter, Depends, HTTPException, Query, Request
from sqlalchemy import and_, exists, or_, select
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.dialects.sqlite import insert as sqlite_insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.regions import RegionalRoom, WorldRegionCache
from app.services.rate_limits import enforce_rate_limit

router = APIRouter()
_REGION_FIELDS = ("city", "town", "municipality", "county", "state")


def _error(status: int, message: str, code: str) -> HTTPException:
    return HTTPException(status_code=status, detail={"message": message, "code": code})


def _coordinates(lat: Any, lng: Any) -> tuple[float, float]:
    try:
        latitude, longitude = float(lat), float(lng)
    except (TypeError, ValueError):
        raise _error(422, "Geçerli enlem ve boylam gerekli.", "INVALID_WORLD_COORDINATES") from None
    if (
        not math.isfinite(latitude)
        or not math.isfinite(longitude)
        or latitude < -90
        or latitude > 90
        or longitude < -180
        or longitude > 180
    ):
        raise _error(422, "Geçersiz konum.", "INVALID_WORLD_COORDINATES")
    return latitude, longitude


def _ip_identity(request: Request) -> str:
    address = request.client.host if request.client else "unknown"
    import hashlib
    return hashlib.sha256(address.encode("utf-8")).hexdigest()


async def _reverse_geocode(latitude: float, longitude: float) -> dict[str, Any] | None:
    try:
        async with httpx.AsyncClient(timeout=3.0, headers={
            "User-Agent": "BENApp/1.0",
            "Accept": "application/json",
        }) as client:
            response = await client.get(
                "https://nominatim.openstreetmap.org/reverse",
                params={
                    "format": "jsonv2",
                    "lat": f"{latitude:.6f}",
                    "lon": f"{longitude:.6f}",
                    "zoom": 10,
                    "addressdetails": 1,
                },
            )
            response.raise_for_status()
            data = response.json()
    except (httpx.HTTPError, ValueError):
        return None
    return data if isinstance(data, dict) else None


async def _rate_geocoder(db: AsyncSession) -> None:
    # DB-backed global bucket applies across application workers. Cached lookups
    # never consume the public geocoder's one-request-per-second allowance.
    await enforce_rate_limit(
        db,
        "world-nominatim-global",
        limit=1,
        window_seconds=1,
    )


async def _resolve_region(
    db: AsyncSession,
    latitude: float,
    longitude: float,
) -> tuple[str, str]:
    lat_bucket = int(round(latitude * 100))
    lng_bucket = int(round(longitude * 100))
    cached = await db.get(WorldRegionCache, (lat_bucket, lng_bucket))
    now = datetime.now(UTC)
    if cached is not None:
        updated = cached.updated_at
        if updated.tzinfo is None:
            updated = updated.replace(tzinfo=UTC)
        if updated >= now - timedelta(days=30):
            return cached.region, cached.country.upper()

    await _rate_geocoder(db)
    geo = await _reverse_geocode(latitude, longitude)
    address = geo.get("address") if isinstance(geo, dict) else None
    address = address if isinstance(address, dict) else {}
    region = next(
        (str(address.get(field, "")).strip() for field in _REGION_FIELDS if str(address.get(field, "")).strip()),
        "",
    )
    country = str(address.get("country_code", "TR")).strip().upper()
    if not re.fullmatch(r"[A-Z]{2}", country):
        country = "TR"
    resolved = region or "Bölgesel BEN"

    # Do not cache provider failure: a temporary outage must not poison a
    # coordinate bucket with a fabricated regional label.
    if address:
        if cached is None:
            cached = WorldRegionCache(
                lat_bucket=lat_bucket,
                lng_bucket=lng_bucket,
                region=resolved,
                country=country,
                updated_at=now,
            )
            db.add(cached)
        else:
            cached.region = resolved
            cached.country = country
            cached.updated_at = now
        await db.commit()
    else:
        await db.rollback()
    return resolved, country


def _room_slug(country: str, region: str) -> str:
    source = f"{country}-{region}".casefold()
    normalized = unicodedata.normalize("NFKD", source)
    ascii_text = normalized.encode("ascii", "ignore").decode("ascii")
    slug = re.sub(r"[^a-z0-9]+", "-", ascii_text).strip("-")
    return (slug or f"{country.lower()}-regional-ben")[:180]


async def _get_or_create_room(
    db: AsyncSession,
    region: str,
    country: str,
) -> RegionalRoom:
    slug = _room_slug(country, region)
    dialect = db.bind.dialect.name if db.bind is not None else ""
    statement = (
        pg_insert(RegionalRoom).values(slug=slug, name=region, country=country).on_conflict_do_nothing(
            index_elements=[RegionalRoom.slug]
        )
        if dialect == "postgresql"
        else sqlite_insert(RegionalRoom).values(slug=slug, name=region, country=country).on_conflict_do_nothing(
            index_elements=[RegionalRoom.slug]
        )
    )
    await db.execute(statement)
    await db.commit()
    room = await db.scalar(select(RegionalRoom).where(RegionalRoom.slug == slug))
    if room is None:
        raise _error(503, "Bölgesel BEN odası şu anda oluşturulamadı.", "REGIONAL_ROOM_UNAVAILABLE")
    return room


@router.get("/regions/resolve", tags=["world"])
async def resolve_region(
    request: Request,
    lat: str = Query(...),
    lng: str = Query(...),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    await enforce_rate_limit(db, f"world-region-ip:{_ip_identity(request)}", limit=180, window_seconds=60)
    latitude, longitude = _coordinates(lat, lng)
    region, country = await _resolve_region(db, latitude, longitude)
    return {"ok": True, "region": region, "country": country, "lat": latitude, "lng": longitude}


@router.get("/regional/rooms", tags=["world"])
async def get_regional_room(
    request: Request,
    lat: str = Query(...),
    lng: str = Query(...),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    await enforce_rate_limit(db, f"world-regional-room-ip:{_ip_identity(request)}", limit=180, window_seconds=60)
    latitude, longitude = _coordinates(lat, lng)
    region, country = await _resolve_region(db, latitude, longitude)
    room = await _get_or_create_room(db, region, country)
    room_json = {"id": room.id, "slug": room.slug, "name": room.name, "country": room.country}
    return {"ok": True, "room_id": room.id, "region": room.name, "country": room.country, "room": room_json}


@router.get("/places/search", tags=["world"])
async def search_places(
    request: Request,
    q: str = Query(..., min_length=3, max_length=100),
    limit: int = Query(default=8, ge=1, le=8),
    db: AsyncSession = Depends(get_db),
) -> dict[str, Any]:
    clean = " ".join(re.sub(r"[\x00-\x1f\x7f]", " ", q).split())
    if len(clean) < 3 or len(clean) > 100:
        raise _error(422, "Yer araması 3-100 karakter arasında olmalı.", "INVALID_PLACE_SEARCH")
    await enforce_rate_limit(db, f"world-place-search-ip:{_ip_identity(request)}", limit=60, window_seconds=60)
    await _rate_geocoder(db)
    try:
        async with httpx.AsyncClient(timeout=5.0, headers={
            "User-Agent": "BENApp/1.0 (map place search)",
            "Accept": "application/json",
        }) as client:
            response = await client.get(
                "https://nominatim.openstreetmap.org/search",
                params={"format": "jsonv2", "addressdetails": 1, "limit": limit, "q": clean},
            )
            response.raise_for_status()
            results = response.json()
    except (httpx.HTTPError, ValueError):
        raise _error(503, "Yer arama şu anda kullanılamıyor.", "PLACE_SEARCH_UNAVAILABLE") from None
    if not isinstance(results, list):
        raise _error(503, "Yer arama sağlayıcısından geçersiz yanıt alındı.", "PLACE_SEARCH_UNAVAILABLE")

    places: list[dict[str, Any]] = []
    for item in results:
        if not isinstance(item, dict):
            continue
        try:
            latitude, longitude = float(item.get("lat")), float(item.get("lon"))
        except (TypeError, ValueError):
            continue
        if (
            not math.isfinite(latitude)
            or not math.isfinite(longitude)
            or not -90 <= latitude <= 90
            or not -180 <= longitude <= 180
        ):
            continue
        display_name = str(item.get("display_name", "")).strip()
        if not display_name:
            continue
        name = str(item.get("name", "")).strip() or display_name.split(",", 1)[0].strip()
        if not name:
            continue
        category = str(item.get("addresstype") or item.get("type") or item.get("class") or "place").strip()
        place: dict[str, Any] = {
            "name": name,
            "display_name": display_name,
            "lat": latitude,
            "lng": longitude,
            "category": category or "place",
        }
        raw_bounds = item.get("boundingbox")
        if isinstance(raw_bounds, list) and len(raw_bounds) >= 4:
            try:
                south, north, west, east = (float(value) for value in raw_bounds[:4])
            except (TypeError, ValueError):
                pass
            else:
                if (
                    all(math.isfinite(value) for value in (south, west, north, east))
                    and -90 <= south <= north <= 90
                    and -180 <= west <= 180
                    and -180 <= east <= 180
                ):
                    place["bounds"] = {"south": south, "west": west, "north": north, "east": east}
        places.append(place)
    return {"ok": True, "places": places, "attribution": "© OpenStreetMap contributors"}
