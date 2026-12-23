from __future__ import annotations

import asyncio
import hashlib
import os
import sqlite3
from pathlib import Path

import pytest

from scripts.sqlite_import_preflight import build_preflight_report
from scripts.sqlite_inventory import build_inventory
from scripts.sqlite_media_preflight import build_media_preflight
from scripts.sqlite_schema_column_audit import _build_php_schema, build_column_audit
from scripts.sqlite_value_preflight import build_value_preflight
from scripts.sqlite_postgres_import_rehearsal import run_postgres_import_rehearsal


TARGET_URL = os.environ.get("BEN_MIGRATION_REHEARSAL_TARGET_URL")
AS_OF = "2026-12-24T12:00:00+00:00"
CREATED_AT = "2026-12-24T10:00:00+00:00"
EXPIRES_AT = "2027-01-01T00:00:00+00:00"
MEDIA_FILENAME = "u_1_rehearsal.jpg"


def _source_snapshot(path: Path) -> sqlite3.Connection:
    connection, _ = _build_php_schema()
    connection.execute(
        "CREATE TABLE schema_migrations (version TEXT PRIMARY KEY)"
    )
    connection.execute(
        "INSERT INTO schema_migrations(version) VALUES (?)",
        ("001_core",),
    )
    connection.execute(
        """
        INSERT INTO users(id, username, email, password_hash, created_at)
        VALUES (?, ?, ?, ?, ?)
        """,
        (1, "rehearsal-user", "rehearsal@example.test", "legacy-password-hash", CREATED_AT),
    )
    connection.execute(
        """
        INSERT INTO sessions(token, user_id, expires_at, created_at)
        VALUES (?, ?, ?, ?)
        """,
        ("legacy-session-token", 1, EXPIRES_AT, CREATED_AT),
    )
    connection.execute(
        """
        INSERT INTO memories(
            id, user_id, title, body, lat, lng, location_accuracy,
            media_type, privacy, post_type, expires_at, media_url, created_at,
            client_id, tags, text_card_style, entry_format, location_captured_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        (
            10, 1, "rehearsal memory", "synthetic content", 41.0, 29.0, 4.0,
            "image", "public", "memory", None,
            f"/uploads/media/{MEDIA_FILENAME}", CREATED_AT,
            "rehearsal-client-id", "[]", "paper", "post", CREATED_AT,
        ),
    )
    media_bytes = b"\xff\xd8\xff" + b"synthetic jpeg bytes for PostgreSQL rollback rehearsal"
    media_hash = hashlib.sha256(media_bytes).hexdigest()
    connection.execute(
        """
        INSERT INTO media_moderation_assets(
            filename, user_id, sha256, mime, status, provider, categories,
            moderated_at, created_at, reviewed_by, reviewed_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        (
            MEDIA_FILENAME, 1, media_hash, "image/jpeg", "approved",
            "synthetic-reviewer", '["image"]', CREATED_AT, CREATED_AT, None, None,
        ),
    )
    connection.commit()

    destination = sqlite3.connect(path)
    connection.backup(destination)
    destination.close()
    return connection


@pytest.mark.skipif(
    not TARGET_URL,
    reason="Set BEN_MIGRATION_REHEARSAL_TARGET_URL only in the isolated PostgreSQL migration workflow.",
)
def test_postgres_import_rehearsal_inserts_then_rolls_back_all_rows(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline-rehearsal.sqlite"
    media_root = tmp_path / "media"
    media_root.mkdir()
    media_bytes = b"\xff\xd8\xff" + b"synthetic jpeg bytes for PostgreSQL rollback rehearsal"
    (media_root / MEDIA_FILENAME).write_bytes(media_bytes)

    php_connection = _source_snapshot(database)
    try:
        inventory = build_inventory(database)
        structural = build_preflight_report(inventory)
        column_audit = build_column_audit()
        media_report = build_media_preflight(
            database,
            media_roots={"approved_media": media_root},
        )
        value_report = build_value_preflight(
            database,
            inventory=inventory,
            structural_report=structural,
            column_audit=column_audit,
            media_report=media_report,
        )
        assert structural["structural_preflight_passed"] is True
        assert column_audit["structural_column_audit_passed"] is True
        assert media_report["preflight_passed"] is True
        assert value_report["preflight_passed"] is True

        report = asyncio.run(
            run_postgres_import_rehearsal(
                database,
                inventory=inventory,
                structural_report=structural,
                column_audit=column_audit,
                value_report=value_report,
                media_report=media_report,
                as_of=AS_OF,
                target_url=TARGET_URL or "",
                acknowledge_isolated_target=True,
                batch_size=2,
            )
        )

        assert report["target_database"] == "benapp_migration_rehearsal"
        assert report["sqlite_transform_dry_run_passed"] is True
        assert report["target_tables_verified_empty_before"] >= 46
        assert report["rows_inserted_inside_transaction"] == 4
        assert report["rows_inserted_by_target"]["users"] == 1
        assert report["rows_inserted_by_target"]["sessions"] == 1
        assert report["rows_inserted_by_target"]["memories"] == 1
        assert report["rows_inserted_by_target"]["media_assets"] == 1
        assert report["target_rows_after_insert"]["users"] == 1
        assert report["target_rows_after_insert"]["memories"] == 1
        assert report["target_rows_after_insert"]["media_assets"] == 1
        assert report["transaction_rolled_back"] is True
        assert all(value == 0 for value in report["target_rows_after_rollback"].values())
        assert report["target_rows_persisted"] is False
        assert report["records_committed"] is False
        assert report["media_files_copied"] is False
        assert report["row_values_exported"] is False
        assert report["generated_media_asset_sequence_may_advance"] is True
    finally:
        php_connection.close()



@pytest.mark.parametrize(
    ("target_url", "message"),
    [
        (
            "postgresql+asyncpg://benapp:secret@production.example:5432/benapp_migration_rehearsal",
            "remote PostgreSQL host",
        ),
        (
            "postgresql+asyncpg://benapp:secret@127.0.0.1:5432/production",
            "database name",
        ),
        (
            "postgresql://benapp:secret@127.0.0.1:5432/benapp_migration_rehearsal",
            "postgresql+asyncpg driver",
        ),
    ],
)
def test_postgres_rehearsal_refuses_non_isolated_target_urls(
    tmp_path: Path,
    target_url: str,
    message: str,
) -> None:
    with pytest.raises(ValueError, match=message):
        asyncio.run(
            run_postgres_import_rehearsal(
                tmp_path / "not-opened.sqlite",
                inventory={},
                structural_report={},
                column_audit={},
                value_report={},
                media_report={},
                as_of=AS_OF,
                target_url=target_url,
                acknowledge_isolated_target=True,
            )
        )
