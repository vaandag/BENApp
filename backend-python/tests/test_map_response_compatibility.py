from __future__ import annotations

import asyncio
from types import SimpleNamespace

import pytest
from fastapi import HTTPException
from starlette.requests import Request

from app.api.routes import memories


class _Result:
    def all(self) -> list:
        return []


class _EmptyMapDatabase:
    async def scalar(self, _statement):
        return 0

    async def execute(self, _statement):
        return _Result()


def _request(path: str, query: str) -> Request:
    return Request(
        {
            "type": "http",
            "http_version": "1.1",
            "method": "GET",
            "scheme": "http",
            "path": path,
            "raw_path": path.encode("ascii"),
            "query_string": query.encode("ascii"),
            "headers": [],
            "client": ("127.0.0.1", 12345),
            "server": ("testserver", 80),
        }
    )


async def _no_rate_limit(*_args, **_kwargs) -> None:
    return None


def test_map_discovery_keeps_legacy_ok_envelope(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(memories, "_rate_limit", _no_rate_limit)
    result = asyncio.run(
        memories.map_discovery(
            _request(
                "/api/memories/map",
                "south=40&west=28&north=42&east=30",
            ),
            authorization=None,
            db=_EmptyMapDatabase(),
        )
    )

    assert result == {
        "ok": True,
        "items": [],
        "total_count": 0,
        "next_cursor": 0,
        "has_more": False,
    }


def test_map_density_keeps_legacy_ok_envelope(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(memories, "_rate_limit", _no_rate_limit)
    result = asyncio.run(
        memories.map_density(
            _request(
                "/api/memories/map-density",
                "south=40&west=28&north=42&east=30",
            ),
            authorization=None,
            db=_EmptyMapDatabase(),
        )
    )

    assert result == {
        "ok": True,
        "cells": [],
        "total_count": 0,
        "cell_size": 0.05,
    }


@pytest.mark.parametrize("value", ["not-a-number", "", "NaN", "Infinity"])
def test_map_invalid_limit_uses_legacy_422_error(
    monkeypatch: pytest.MonkeyPatch,
    value: str,
) -> None:
    monkeypatch.setattr(memories, "_rate_limit", _no_rate_limit)
    with pytest.raises(HTTPException) as caught:
        asyncio.run(
            memories.map_discovery(
                _request(
                    "/api/memories/map",
                    f"south=40&west=28&north=42&east=30&limit={value}",
                ),
                authorization=None,
                db=_EmptyMapDatabase(),
            )
        )

    assert caught.value.status_code == 422
    assert caught.value.detail["code"] == "INVALID_MAP_QUERY"


@pytest.mark.parametrize("value", ["0", "-1", "not-a-number"])
def test_map_invalid_cursor_uses_legacy_422_error(
    monkeypatch: pytest.MonkeyPatch,
    value: str,
) -> None:
    monkeypatch.setattr(memories, "_rate_limit", _no_rate_limit)
    with pytest.raises(HTTPException) as caught:
        asyncio.run(
            memories.map_discovery(
                _request(
                    "/api/memories/map",
                    f"south=40&west=28&north=42&east=30&before_id={value}",
                ),
                authorization=None,
                db=_EmptyMapDatabase(),
            )
        )

    assert caught.value.status_code == 422
    assert caught.value.detail["code"] == "INVALID_MAP_QUERY"


@pytest.mark.parametrize("value", ["not-a-number", "", "NaN", "Infinity"])
def test_map_density_invalid_limit_uses_legacy_422_error(
    monkeypatch: pytest.MonkeyPatch,
    value: str,
) -> None:
    monkeypatch.setattr(memories, "_rate_limit", _no_rate_limit)
    with pytest.raises(HTTPException) as caught:
        asyncio.run(
            memories.map_density(
                _request(
                    "/api/memories/map-density",
                    f"south=40&west=28&north=42&east=30&limit={value}",
                ),
                authorization=None,
                db=_EmptyMapDatabase(),
            )
        )

    assert caught.value.status_code == 422
    assert caught.value.detail["code"] == "INVALID_MAP_DENSITY_QUERY"
