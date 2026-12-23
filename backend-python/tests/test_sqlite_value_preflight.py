from __future__ import annotations

import hashlib
import json
import sqlite3
from pathlib import Path

from scripts.sqlite_inventory import build_inventory
from scripts.sqlite_value_preflight import build_value_preflight, main
from scripts.sqlite_import_preflight import load_contract


def _stored_name(filename: str) -> str:
    suffix = Path(filename).suffix.removeprefix(".").lower()
    digest = hashlib.sha256(filename.encode("utf-8")).hexdigest()[:32]
    return f"{digest}.{suffix}"


def _snapshot(path: Path) -> dict[str, str]:
    approved_name = "u_7_media-a.jpg"
    pending_name = "u_8_review-b.mp4"
    avatar_name = "u_7_avatar-c.png"
    approved_bytes = b"approved image bytes"
    pending_bytes = b"pending video bytes"
    avatar_bytes = b"avatar image bytes"
    with sqlite3.connect(path) as connection:
        connection.execute(
            "CREATE TABLE users (id INTEGER, created_at TEXT, avatar_url TEXT)"
        )
        connection.execute("CREATE TABLE sessions (token TEXT)")
        connection.execute("CREATE TABLE comments (updated_at TEXT)")
        connection.execute("CREATE TABLE lives (place TEXT)")
        connection.execute(
            "CREATE TABLE media_moderation_assets "
            "(filename TEXT, sha256 TEXT, status TEXT, mime TEXT, categories TEXT)"
        )
        connection.execute("CREATE TABLE memories (media_url TEXT)")
        connection.execute("CREATE TABLE schema_migrations (version TEXT)")
        contract = load_contract()
        defined = {
            row[0]
            for row in connection.execute(
                "SELECT name FROM sqlite_master WHERE type='table'"
            )
        }
        for table in (item["source"] for item in contract["mappings"]):
            if table not in defined:
                connection.execute(f'CREATE TABLE "{table}" (placeholder INTEGER)')
        connection.executemany(
            "INSERT INTO users(id, created_at, avatar_url) VALUES (?, ?, ?)",
            [(7, "2026-12-24T10:00:00+00:00", f"/uploads/avatars/{avatar_name}")],
        )
        connection.executemany(
            "INSERT INTO sessions(token) VALUES (?)",
            [("a" * 64,), ("legacy bearer token",)],
        )
        connection.execute(
            "INSERT INTO comments(updated_at) VALUES (?)",
            ("2026-12-24T10:01:00+00:00",),
        )
        connection.executemany(
            "INSERT INTO lives(place) VALUES (?)",
            [(None,), ("Istanbul",)],
        )
        connection.executemany(
            "INSERT INTO media_moderation_assets(filename, sha256, status, mime, categories) "
            "VALUES (?, ?, ?, ?, ?)",
            [
                (
                    approved_name,
                    hashlib.sha256(approved_bytes).hexdigest(),
                    "approved",
                    "image/jpeg",
                    '["image","face"]',
                ),
                (
                    pending_name,
                    hashlib.sha256(pending_bytes).hexdigest(),
                    "review",
                    "video/mp4",
                    '["video"]',
                ),
            ],
        )
        connection.executemany(
            "INSERT INTO memories(media_url) VALUES (?)",
            [
                (f"/uploads/media/{approved_name}",),
                (f"https://legacy.example/uploads/media/{approved_name}?v=1",),
            ],
        )
        connection.execute("INSERT INTO schema_migrations(version) VALUES ('001_core')")

    return {
        "approved_name": approved_name,
        "pending_name": pending_name,
        "avatar_name": avatar_name,
        "approved_sha256": hashlib.sha256(approved_bytes).hexdigest(),
        "pending_sha256": hashlib.sha256(pending_bytes).hexdigest(),
        "avatar_sha256": hashlib.sha256(avatar_bytes).hexdigest(),
    }


def _column(
    source: str,
    *,
    transform: str = "none",
    checks: list[str] | None = None,
    conversion: str = "direct",
    target_kind: str = "text",
    nullable: bool = True,
    max_length: int | None = None,
) -> dict:
    return {
        "source": source,
        "target": source,
        "source_affinity": "text",
        "target_kind": target_kind,
        "target_nullable": nullable,
        "target_max_length": max_length,
        "conversion": conversion,
        "value_transform": transform,
        "value_checks": checks or [],
        "requires_source_value_scan": bool(checks) or transform != "none",
    }


def _evidence(database: Path, names: dict[str, str]) -> tuple[dict, dict, dict, dict]:
    inventory = build_inventory(database)
    contract = load_contract()
    audit_tables = []
    columns_by_table = {
        "users": [
            _column(
                "created_at",
                checks=["parse_every_timestamp_and_reject_ambiguous_timezone"],
                conversion="parse_timestamp_normalize_utc",
                target_kind="datetime",
                nullable=False,
            ),
            _column(
                "avatar_url",
                transform=contract["column_value_transforms"]["users"]["avatar_url"],
            ),
        ],
        "sessions": [
            _column(
                "token",
                transform=contract["column_value_transforms"]["sessions"]["token"],
                checks=["scan_max_string_length_80"],
                max_length=80,
                nullable=False,
            )
        ],
        "comments": [
            _column(
                "updated_at",
                checks=["parse_every_timestamp_and_reject_ambiguous_timezone"],
                conversion="parse_timestamp_normalize_utc",
                target_kind="datetime",
                nullable=False,
            )
        ],
        "lives": [
            _column(
                "place",
                transform=contract["column_value_transforms"]["lives"]["place"],
                checks=["scan_max_string_length_200"],
                max_length=200,
                nullable=False,
            )
        ],
        "media_moderation_assets": [
            _column(
                "filename",
                transform=contract["column_value_transforms"]["media_moderation_assets"]["filename"],
            ),
            _column(
                "status",
                transform=contract["column_value_transforms"]["media_moderation_assets"]["status"],
            ),
            _column(
                "categories",
                transform=contract["column_value_transforms"]["media_moderation_assets"]["categories"],
                checks=["parse_every_json_value_and_validate_expected_shape"],
                conversion="parse_json_text_validate_shape",
                target_kind="json",
            ),
        ],
        "memories": [
            _column(
                "media_url",
                transform=contract["column_value_transforms"]["memories"]["media_url"],
            )
        ],
    }
    for mapping in contract["mappings"]:
        audit_tables.append(
            {
                "source_table": mapping["source"],
                "target_table": mapping["target"],
                "mapped_columns": columns_by_table.get(mapping["source"], []),
            }
        )

    structural = {
        "format": "benapp-sqlite-import-preflight/v1",
        "structural_preflight_passed": True,
        "source_schema_sha256": inventory["schema_sha256"],
        "source_total_rows": inventory["summary"]["total_rows"],
    }
    column_audit = {
        "format": "benapp-sqlite-column-audit/v1",
        "structural_column_audit_passed": True,
        "table_count": len(audit_tables),
        "tables": audit_tables,
        "errors": [],
    }
    media = {
        "format": "benapp-sqlite-media-preflight/v1",
        "preflight_passed": True,
        "source_media_rows": 2,
        "verified_media_files": 2,
        "nonempty_memory_media_references": 2,
        "verified_memory_media_references": 2,
        "nonempty_avatar_references": 1,
        "verified_avatar_files": 1,
        "planned_files": [
            {
                "kind": "media",
                "legacy_filename": names["approved_name"],
                "stored_name": _stored_name(names["approved_name"]),
                "status": "approved",
                "sha256": names["approved_sha256"],
                "mime_type": "image/jpeg",
                "checksum_verified": True,
            },
            {
                "kind": "media",
                "legacy_filename": names["pending_name"],
                "stored_name": _stored_name(names["pending_name"]),
                "status": "pending",
                "sha256": names["pending_sha256"],
                "mime_type": "video/mp4",
                "checksum_verified": True,
            },
            {
                "kind": "avatar",
                "user_id": 7,
                "legacy_filename": names["avatar_name"],
                "stored_name": _stored_name(names["avatar_name"]),
                "sha256": names["avatar_sha256"],
                "mime_type": "image/png",
                "checksum_computed": True,
            },
        ],
        "errors": [],
    }
    return inventory, structural, column_audit, media


def test_value_preflight_passes_and_never_exports_private_row_values(tmp_path: Path) -> None:
    database = tmp_path / "offline.sqlite"
    names = _snapshot(database)
    inventory, structural, audit, media = _evidence(database, names)
    before = hashlib.sha256(database.read_bytes()).hexdigest()

    report = build_value_preflight(
        database,
        inventory=inventory,
        structural_report=structural,
        column_audit=audit,
        media_report=media,
    )

    after = hashlib.sha256(database.read_bytes()).hexdigest()
    assert report["preflight_passed"] is True
    assert report["source_inventory_verified"] is True
    assert report["source_table_row_counts_verified"] is True
    assert report["media_reconciliation"]["media_rows"] == 2
    assert report["media_reconciliation"]["memory_media_references"] == 2
    assert report["media_reconciliation"]["avatar_references"] == 1
    assert report["database_modified"] is False
    assert report["postgresql_connected"] is False
    assert report["records_imported"] is False
    assert report["row_values_exported"] is False
    assert report["rehearsal_ready"] is False
    rendered = json.dumps(report, ensure_ascii=False)
    assert "legacy bearer token" not in rendered
    assert names["approved_name"] not in rendered
    assert before == after


def test_value_preflight_blocks_invalid_transforms_and_ambiguous_timestamps(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline.sqlite"
    names = _snapshot(database)
    with sqlite3.connect(database) as connection:
        connection.execute("UPDATE sessions SET token = '' WHERE token = 'legacy bearer token'")
        connection.execute("UPDATE comments SET updated_at = '2026-12-24 10:01:00'")
        connection.execute("UPDATE lives SET place = ?", ("x" * 201,))
        connection.execute("UPDATE media_moderation_assets SET categories = '{bad json}'")
    inventory, structural, audit, media = _evidence(database, names)

    report = build_value_preflight(
        database,
        inventory=inventory,
        structural_report=structural,
        column_audit=audit,
        media_report=media,
    )

    assert report["preflight_passed"] is False
    issue_codes = {item["code"] for item in report["issues"]}
    assert "invalid_legacy_session_token" in issue_codes
    assert "timestamp_timezone_missing" in issue_codes
    assert "target_text_length_exceeded" in issue_codes
    assert "invalid_json_value" in issue_codes


def test_value_preflight_rejects_inventory_and_media_evidence_mismatch(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline.sqlite"
    names = _snapshot(database)
    inventory, structural, audit, media = _evidence(database, names)
    inventory["tables"][0]["rows_sha256"] = "0" * 64
    media["planned_files"] = [
        item for item in media["planned_files"]
        if item.get("legacy_filename") != names["pending_name"]
    ]

    report = build_value_preflight(
        database,
        inventory=inventory,
        structural_report=structural,
        column_audit=audit,
        media_report=media,
    )

    assert report["preflight_passed"] is False
    assert any("inventory" in error.lower() for error in report["errors"])
    issue_codes = {item["code"] for item in report["issues"]}
    assert "media_row_missing_verified_file_plan" in issue_codes
    assert "media_plan_contains_unmatched_rows" in issue_codes


def test_cli_requires_offline_backup_acknowledgement(tmp_path: Path) -> None:
    database = tmp_path / "offline.sqlite"
    _snapshot(database)

    assert main([str(database), "--inventory", "inventory.json", "--structural-report", "structure.json",
                 "--column-audit", "columns.json", "--media-report", "media.json"]) == 2
