from __future__ import annotations

import json
import sqlite3
from pathlib import Path

from scripts.sqlite_inventory import build_inventory, main


def _create_database(path: Path, *, reverse_insert: bool = False) -> None:
    connection = sqlite3.connect(path)
    connection.execute("PRAGMA foreign_keys = ON")
    connection.executescript(
        """
        CREATE TABLE schema_migrations (
            version TEXT PRIMARY KEY,
            applied_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        );
        CREATE TABLE users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            email TEXT NOT NULL UNIQUE,
            password_hash TEXT NOT NULL,
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        );
        CREATE TABLE memories (
            id INTEGER PRIMARY KEY,
            user_id INTEGER NOT NULL REFERENCES users(id),
            body TEXT NOT NULL,
            location_accuracy REAL
        );
        CREATE TABLE unkeyed_values (label TEXT NOT NULL, value INTEGER NOT NULL);
        CREATE INDEX ix_memories_user_id ON memories(user_id);
        CREATE TRIGGER users_no_email_update
        BEFORE UPDATE OF email ON users
        BEGIN
            SELECT RAISE(ABORT, 'email updates are disabled in this fixture');
        END;
        INSERT INTO schema_migrations(version, applied_at)
        VALUES ('001_core', '2026-01-01 00:00:00');
        INSERT INTO schema_migrations(version, applied_at)
        VALUES ('002_social', '2026-01-01 00:00:00');
        """
    )

    users = [
        (10, "first@example.invalid", "secret-hash-one", "2026-01-01 00:00:00"),
        (20, "second@example.invalid", "secret-hash-two", "2026-01-01 00:00:00"),
    ]
    memories = [
        (101, 10, "private memory one", 12.5),
        (102, 20, "private memory two", 7.0),
    ]
    unkeyed = [("zulu", 2), ("alpha", 1)]

    if reverse_insert:
        users.reverse()
        memories.reverse()
        unkeyed.reverse()

    connection.executemany(
        "INSERT INTO users(id, email, password_hash, created_at) VALUES (?, ?, ?, ?)",
        users,
    )
    connection.executemany(
        "INSERT INTO memories(id, user_id, body, location_accuracy) "
        "VALUES (?, ?, ?, ?)",
        memories,
    )
    connection.executemany(
        "INSERT INTO unkeyed_values(label, value) VALUES (?, ?)",
        unkeyed,
    )
    connection.commit()
    connection.close()


def _table(report: dict, name: str) -> dict:
    return next(table for table in report["tables"] if table["name"] == name)


def test_inventory_reports_schema_rows_migrations_and_integrity(tmp_path: Path) -> None:
    database = tmp_path / "ben.sqlite"
    _create_database(database)

    report = build_inventory(database)

    assert report["format"] == "benapp-sqlite-inventory/v1"
    assert report["migration_versions"] == {
        "schema_migrations": ["001_core", "002_social"]
    }
    assert report["summary"]["integrity_ok"] is True
    assert report["summary"]["foreign_keys_ok"] is True
    assert report["summary"]["table_count"] == 4
    assert report["summary"]["total_rows"] == 8

    users = _table(report, "users")
    assert users["row_count"] == 2
    id_column = next(column for column in users["columns"] if column["name"] == "id")
    assert id_column["primary_key_order"] == 1
    assert any(index["unique"] for index in users["indexes"])
    assert _table(report, "memories")["foreign_keys"][0]["referenced_table"] == "users"
    assert _table(report, "users")["triggers"] == ["users_no_email_update"]


def test_inventory_does_not_expose_row_values(tmp_path: Path) -> None:
    database = tmp_path / "ben.sqlite"
    _create_database(database)

    rendered = json.dumps(build_inventory(database), ensure_ascii=False)

    assert "first@example.invalid" not in rendered
    assert "secret-hash-one" not in rendered
    assert "private memory one" not in rendered
    assert len(_table(build_inventory(database), "users")["rows_sha256"]) == 64


def test_row_checksums_are_stable_across_insert_order(tmp_path: Path) -> None:
    first = tmp_path / "first.sqlite"
    second = tmp_path / "second.sqlite"
    _create_database(first)
    _create_database(second, reverse_insert=True)

    first_report = build_inventory(first)
    second_report = build_inventory(second)

    assert first_report["schema_sha256"] == second_report["schema_sha256"]
    for table_name in ("users", "memories", "unkeyed_values", "schema_migrations"):
        assert _table(first_report, table_name)["rows_sha256"] == _table(
            second_report, table_name
        )["rows_sha256"]


def test_checksum_changes_when_source_data_changes(tmp_path: Path) -> None:
    database = tmp_path / "ben.sqlite"
    _create_database(database)
    before = build_inventory(database)

    connection = sqlite3.connect(database)
    connection.execute(
        "UPDATE memories SET body = ? WHERE id = ?",
        ("changed memory body", 101),
    )
    connection.commit()
    connection.close()

    after = build_inventory(database)
    assert _table(before, "memories")["rows_sha256"] != _table(
        after, "memories"
    )["rows_sha256"]


def test_inventory_detects_foreign_key_violations(tmp_path: Path) -> None:
    database = tmp_path / "ben.sqlite"
    _create_database(database)

    connection = sqlite3.connect(database)
    connection.execute("PRAGMA foreign_keys = OFF")
    connection.execute(
        "INSERT INTO memories(id, user_id, body, location_accuracy) "
        "VALUES (999, 404, 'orphan', 5.0)"
    )
    connection.commit()
    connection.close()

    report = build_inventory(database)
    assert report["summary"]["integrity_ok"] is True
    assert report["summary"]["foreign_keys_ok"] is False
    assert report["sqlite"]["foreign_key_violation_count"] == 1
    assert report["sqlite"]["foreign_key_violation_samples"][0]["table"] == "memories"


def test_inventory_uses_the_source_without_mutating_it(tmp_path: Path) -> None:
    database = tmp_path / "ben.sqlite"
    _create_database(database)

    before = sqlite3.connect(database)
    before_count = before.execute("SELECT COUNT(*) FROM memories").fetchone()[0]
    before_version = before.execute("PRAGMA user_version").fetchone()[0]
    before.close()

    build_inventory(database)

    after = sqlite3.connect(database)
    after_count = after.execute("SELECT COUNT(*) FROM memories").fetchone()[0]
    after_version = after.execute("PRAGMA user_version").fetchone()[0]
    after.close()

    assert after_count == before_count
    assert after_version == before_version



def test_cli_refuses_to_overwrite_the_source_database(tmp_path: Path) -> None:
    database = tmp_path / "ben.sqlite"
    _create_database(database)

    assert main([str(database), "--output", str(database)]) == 2

    connection = sqlite3.connect(database)
    assert connection.execute("SELECT COUNT(*) FROM users").fetchone()[0] == 2
    connection.close()
