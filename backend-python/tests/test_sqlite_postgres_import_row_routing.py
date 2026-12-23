from __future__ import annotations

from scripts.sqlite_postgres_import import _target_row_pairs
from app.models import Base


def test_derived_avatar_row_is_inserted_into_media_assets_not_users() -> None:
    user_row = {"id": 7, "username": "test-user"}
    avatar_row = {"owner_id": 7, "stored_name": "avatar.jpg"}

    rows = _target_row_pairs(
        "users",
        Base.metadata.tables["users"],
        user_row,
        avatar_row,
    )

    assert rows == [
        (Base.metadata.tables["users"], user_row),
        (Base.metadata.tables["media_assets"], avatar_row),
    ]


def test_non_avatar_source_rows_keep_their_contract_target() -> None:
    transformed = {"id": 19, "body": "hello"}

    rows = _target_row_pairs(
        "comments",
        Base.metadata.tables["comments"],
        transformed,
    )

    assert rows == [(Base.metadata.tables["comments"], transformed)]
