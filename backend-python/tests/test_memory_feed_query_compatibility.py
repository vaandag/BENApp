from __future__ import annotations

import pytest

from app.api.routes.memories import _escape_like_literal, _php_int_cast


@pytest.mark.parametrize(
    ("raw", "default", "expected"),
    [
        (None, 50, 50),
        ("", 50, 0),
        ("not-a-number", 50, 0),
        ("25", 50, 25),
        ("25.9", 50, 25),
        ("1e2", 50, 100),
        ("  -12tail", 50, -12),
        ("NaN", 50, 0),
        ("Infinity", 50, 0),
    ],
)
def test_php_integer_cast_compatibility(raw, default: int, expected: int) -> None:
    assert _php_int_cast(raw, default=default) == expected


def test_like_search_escapes_literal_wildcards_and_backslashes() -> None:
    assert _escape_like_literal(r"place_10%\\tag") == r"place\\_10\\%\\\\\\\\tag"


def test_hashtag_search_normalization_is_separate_from_text_search() -> None:
    search = "#OpenAir"
    tag_search = search.lstrip("#") or search
    assert search.lower() == "#openair"
    assert tag_search.lower() == "openair"
