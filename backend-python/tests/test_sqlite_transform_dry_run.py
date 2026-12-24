from __future__ import annotations

import json
import sqlite3
from datetime import datetime
from pathlib import Path

from scripts.sqlite_import_preflight import build_preflight_report
from scripts.sqlite_inventory import build_inventory
from scripts.sqlite_schema_column_audit import _build_php_schema, build_column_audit
from scripts.sqlite_transform_dry_run import build_transform_dry_run, main
from scripts.sqlite_value_preflight import build_value_preflight


AS_OF = "2026-12-24T12:00:00+00:00"
ACTIVE_EXPIRY = "2026-12-24T12:01:00+00:00"
EXPIRED_EXPIRY = "2026-12-24T11:59:00+00:00"
CREATED_AT = "2026-12-24T10:00:00+00:00"


def _snapshot(path: Path) -> sqlite3.Connection:
    connection, _ = _build_php_schema()
    connection.execute(
        "CREATE TABLE schema_migrations (version TEXT PRIMARY KEY)"
    )
    connection.execute(
        "INSERT INTO schema_migrations(version) VALUES (?)",
        ("001_core",),
    )
    connection.executemany(
        """
        INSERT INTO users(id, username, email, password_hash, created_at)
        VALUES (?, ?, ?, ?, ?)
        """,
        [
            (1, "user-one", "one@example.test", "legacy-hash-one", CREATED_AT),
            (2, "user-two", "two@example.test", "legacy-hash-two", CREATED_AT),
        ],
    )
    connection.execute(
        """
        INSERT INTO sessions(token, user_id, expires_at, created_at)
        VALUES (?, ?, ?, ?)
        """,
        ("legacy-session-token", 1, ACTIVE_EXPIRY, CREATED_AT),
    )
    connection.executemany(
        """
        INSERT INTO auth_rate_limits(bucket_key, attempts, reset_at)
        VALUES (?, ?, ?)
        """,
        [
            ("active-bucket", 2, int(datetime.fromisoformat(ACTIVE_EXPIRY).timestamp())),
            ("expired-bucket", 5, int(datetime.fromisoformat(EXPIRED_EXPIRY).timestamp())),
        ],
    )
    connection.executemany(
        """
        INSERT INTO password_recovery_codes(user_id, code_hash, attempts, expires_at, created_at)
        VALUES (?, ?, ?, ?, ?)
        """,
        [
            (1, "recovery-active-hash", 0, ACTIVE_EXPIRY, CREATED_AT),
            (2, "recovery-expired-hash", 3, EXPIRED_EXPIRY, CREATED_AT),
        ],
    )
    connection.executemany(
        """
        INSERT INTO account_deletion_codes(user_id, code_hash, attempts, expires_at, created_at)
        VALUES (?, ?, ?, ?, ?)
        """,
        [
            (1, "deletion-active-hash", 0, ACTIVE_EXPIRY, CREATED_AT),
            (2, "deletion-expired-hash", 3, EXPIRED_EXPIRY, CREATED_AT),
        ],
    )
    connection.execute(
        """
        INSERT INTO lives(id, user_id, title, place, status, viewers, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?)
        """,
        (10, 1, "legacy live", None, "live", 0, CREATED_AT),
    )
    connection.execute(
        """
        INSERT INTO live_peers(peer_id, live_id, user_id, role, joined_at, last_seen_at)
        VALUES (?, ?, ?, ?, ?, ?)
        """,
        ("peer-transient", 10, 1, "host", CREATED_AT, CREATED_AT),
    )
    connection.execute(
        """
        INSERT INTO live_signals(live_id, from_peer, to_peer, kind, payload, created_at)
        VALUES (?, ?, ?, ?, ?, ?)
        """,
        (10, "peer-a", "peer-b", "offer", "transient-payload", CREATED_AT),
    )
    connection.execute(
        """
        INSERT INTO notification_devices(
            user_id, device_id, platform, label, enabled, last_seen_at, created_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?)
        """,
        (1, "device-one", "ios", "test device", 1, CREATED_AT, CREATED_AT),
    )

    connection.commit()
    destination = sqlite3.connect(path)
    connection.backup(destination)
    destination.close()
    return connection


def _evidence(
    database: Path,
) -> tuple[dict, dict, dict, dict, dict]:
    inventory = build_inventory(database)
    structural = build_preflight_report(inventory)
    column_audit = build_column_audit()
    media_report = {
        "format": "benapp-sqlite-media-preflight/v1",
        "preflight_passed": True,
        "source_media_rows": 0,
        "verified_media_files": 0,
        "nonempty_memory_media_references": 0,
        "verified_memory_media_references": 0,
        "nonempty_avatar_references": 0,
        "verified_avatar_files": 0,
        "planned_files": [],
        "errors": [],
    }
    value_report = build_value_preflight(
        database,
        inventory=inventory,
        structural_report=structural,
        column_audit=column_audit,
        media_report=media_report,
    )
    return inventory, structural, column_audit, value_report, media_report


def test_transform_dry_run_streams_rows_and_applies_conditional_copy_policies(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline.sqlite"
    php_connection = _snapshot(database)
    try:
        inventory, structural, column_audit, value, media = _evidence(database)
        assert value["preflight_passed"] is True

        before = database.read_bytes()
        report = build_transform_dry_run(
            database,
            inventory=inventory,
            structural_report=structural,
            column_audit=column_audit,
            value_report=value,
            media_report=media,
            as_of=AS_OF,
            batch_size=2,
        )
        after = database.read_bytes()

        assert report["dry_run_passed"] is True, report["errors"]
        assert report["source_inventory_verified"] is True
        assert report["source_rows_seen"] == 13
        assert report["target_rows_planned"] == 8
        assert report["rows_skipped_by_policy"] == 5
        assert report["rows_rejected"] == 0
        assert report["target_row_counts"]["users"] == 2
        assert report["target_row_counts"]["sessions"] == 1
        assert report["target_row_counts"]["auth_rate_limits"] == 1
        assert report["target_row_counts"]["password_recovery_codes"] == 1
        assert report["target_row_counts"]["account_deletion_codes"] == 1
        assert report["target_row_counts"]["lives"] == 1
        assert report["target_row_counts"]["notification_devices"] == 1
        assert "live_peers" not in report["target_row_counts"]
        assert "live_signals" not in report["target_row_counts"]
        assert report["dependency_order"].index("users") < report["dependency_order"].index("sessions")
        assert report["dependency_order"].index("users") < report["dependency_order"].index("lives")
        assert report["database_modified"] is False
        assert report["postgresql_connected"] is False
        assert report["records_imported"] is False
        assert report["row_values_exported"] is False
        assert report["rehearsal_ready"] is False
        rendered = json.dumps(report, ensure_ascii=False)
        assert "legacy-session-token" not in rendered
        assert "legacy-hash-one" not in rendered
        assert "device-one" not in rendered
        assert before == after
    finally:
        php_connection.close()


def test_transform_dry_run_rejects_naive_cutoff_and_naive_conditional_expiry(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline.sqlite"
    php_connection = _snapshot(database)
    try:
        inventory, structural, column_audit, value, media = _evidence(database)
        try:
            build_transform_dry_run(
                database,
                inventory=inventory,
                structural_report=structural,
                column_audit=column_audit,
                value_report=value,
                media_report=media,
                as_of="2026-12-24T12:00:00",
            )
        except ValueError as error:
            assert "no timezone" in str(error)
        else:
            raise AssertionError("A timezone-naive cutoff must be rejected.")

        with sqlite3.connect(database) as connection:
            connection.execute(
                "UPDATE password_recovery_codes SET expires_at = ? WHERE user_id = 1",
                ("2026-12-24 12:01:00",),
            )
        changed_inventory = build_inventory(database)
        changed_structural = build_preflight_report(changed_inventory)
        changed_audit = build_column_audit()
        changed_media = media
        changed_value = build_value_preflight(
            database,
            inventory=changed_inventory,
            structural_report=changed_structural,
            column_audit=changed_audit,
            media_report=changed_media,
        )
        report = build_transform_dry_run(
            database,
            inventory=changed_inventory,
            structural_report=changed_structural,
            column_audit=changed_audit,
            value_report=changed_value,
            media_report=changed_media,
            as_of=AS_OF,
        )
        assert report["dry_run_passed"] is False
        assert report["rows_rejected"] >= 1
        assert any(
            item["issues"].get("source_timestamp_timezone_missing", 0) > 0
            for item in report["tables"]
        )
    finally:
        php_connection.close()


def test_transform_dry_run_cli_requires_offline_backup_acknowledgement(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline.sqlite"
    php_connection = _snapshot(database)
    php_connection.close()

    assert main(
        [
            str(database),
            "--inventory", "inventory.json",
            "--structural-report", "structural.json",
            "--column-audit", "columns.json",
            "--value-report", "value.json",
            "--media-report", "media.json",
            "--as-of", AS_OF,
        ]
    ) == 2



def test_transform_dry_run_rejects_changed_media_evidence_after_value_scan(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline.sqlite"
    php_connection = _snapshot(database)
    try:
        inventory, structural, column_audit, value, media = _evidence(database)
        changed_media = dict(media)
        changed_media["operator_note"] = "changed after value preflight"

        report = build_transform_dry_run(
            database,
            inventory=inventory,
            structural_report=structural,
            column_audit=column_audit,
            value_report=value,
            media_report=changed_media,
            as_of=AS_OF,
        )

        assert report["dry_run_passed"] is False
        assert any(
            "Media preflight evidence changed" in error
            for error in report["errors"]
        )
    finally:
        php_connection.close()
