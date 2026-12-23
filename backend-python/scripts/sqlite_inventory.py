#!/usr/bin/env python3
"""Read-only, deterministic inventory for a BENApp PHP/SQLite migration rehearsal.

This command never exports row values or modifies the source database. It emits
schema metadata, row counts, aggregate SHA-256 fingerprints and integrity checks
so a separately rehearsed importer can prove that a copy matches its source.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sqlite3
import sys
from pathlib import Path
from typing import Any


FORMAT = "benapp-sqlite-inventory/v1"
OBJECT_TYPES = ("table", "index", "trigger", "view")


def _quote_identifier(value: str) -> str:
    """Quote a SQLite identifier that came from the inspected database."""
    return '"' + value.replace('"', '""') + '"'


def _canonical_json(value: Any) -> bytes:
    return json.dumps(
        value,
        ensure_ascii=False,
        sort_keys=True,
        separators=(",", ":"),
    ).encode("utf-8")


def _update_value(digest: Any, value: Any) -> None:
    """Hash one typed SQLite value with unambiguous length framing."""
    if value is None:
        tag, raw = b"N", b""
    elif isinstance(value, int):
        tag, raw = b"I", str(value).encode("ascii")
    elif isinstance(value, float):
        tag, raw = b"F", value.hex().encode("ascii")
    elif isinstance(value, str):
        tag, raw = b"T", value.encode("utf-8")
    elif isinstance(value, (bytes, bytearray, memoryview)):
        tag, raw = b"B", bytes(value)
    else:
        raise TypeError(f"Unsupported SQLite value type: {type(value).__name__}")

    digest.update(tag)
    digest.update(len(raw).to_bytes(8, byteorder="big"))
    digest.update(raw)


def _table_columns(connection: sqlite3.Connection, table: str) -> list[dict[str, Any]]:
    rows = connection.execute(
        f"PRAGMA table_xinfo({_quote_identifier(table)})"
    ).fetchall()
    return [
        {
            "cid": int(row["cid"]),
            "name": str(row["name"]),
            "type": str(row["type"] or ""),
            "not_null": bool(row["notnull"]),
            "default": row["dflt_value"],
            "primary_key_order": int(row["pk"]),
            "hidden": int(row["hidden"]),
        }
        for row in rows
    ]


def _hash_table_rows(
    connection: sqlite3.Connection,
    table: str,
    columns: list[dict[str, Any]],
) -> tuple[int, str]:
    # Hidden virtual-table implementation columns are not part of SELECT *.
    selected = [column["name"] for column in columns if column["hidden"] != 1]
    digest = hashlib.sha256()
    digest.update(b"BENAPP_SQLITE_TABLE_V1\0")

    if not selected:
        return 0, digest.hexdigest()

    primary_key = sorted(
        (column for column in columns if column["primary_key_order"] > 0),
        key=lambda column: column["primary_key_order"],
    )
    order_by = [column["name"] for column in primary_key] or selected
    projection = ", ".join(_quote_identifier(name) for name in selected)
    ordering = ", ".join(_quote_identifier(name) for name in order_by)
    query = (
        f"SELECT {projection} FROM {_quote_identifier(table)} "
        f"ORDER BY {ordering}"
    )

    count = 0
    for row in connection.execute(query):
        digest.update(b"R")
        for value in row:
            _update_value(digest, value)
        digest.update(b"E")
        count += 1

    return count, digest.hexdigest()


def _table_indexes(connection: sqlite3.Connection, table: str) -> list[dict[str, Any]]:
    result: list[dict[str, Any]] = []
    for index in connection.execute(
        f"PRAGMA index_list({_quote_identifier(table)})"
    ):
        name = str(index["name"])
        index_columns = [
            {
                "sequence": int(column["seqno"]),
                "column_id": int(column["cid"]),
                "name": column["name"],
                "descending": bool(column["desc"]),
                "collation": str(column["coll"] or ""),
                "is_key": bool(column["key"]),
            }
            for column in connection.execute(
                f"PRAGMA index_xinfo({_quote_identifier(name)})"
            )
        ]
        result.append(
            {
                "name": name,
                "unique": bool(index["unique"]),
                "origin": str(index["origin"]),
                "partial": bool(index["partial"]),
                "columns": index_columns,
            }
        )
    return sorted(result, key=lambda item: item["name"])


def _foreign_keys(connection: sqlite3.Connection, table: str) -> list[dict[str, Any]]:
    return [
        {
            "id": int(row["id"]),
            "sequence": int(row["seq"]),
            "referenced_table": str(row["table"]),
            "from_column": str(row["from"]),
            "to_column": str(row["to"] or ""),
            "on_update": str(row["on_update"]),
            "on_delete": str(row["on_delete"]),
            "match": str(row["match"]),
        }
        for row in connection.execute(
            f"PRAGMA foreign_key_list({_quote_identifier(table)})"
        )
    ]


def _migration_versions(
    connection: sqlite3.Connection,
    tables: set[str],
) -> dict[str, list[str]]:
    versions: dict[str, list[str]] = {}
    candidates = (
        ("schema_migrations", "version"),
        ("alembic_version", "version_num"),
    )
    for table, column in candidates:
        if table not in tables:
            continue
        available = {
            str(row["name"])
            for row in connection.execute(
                f"PRAGMA table_xinfo({_quote_identifier(table)})"
            )
        }
        if column not in available:
            versions[table] = []
            continue
        rows = connection.execute(
            f"SELECT {_quote_identifier(column)} "
            f"FROM {_quote_identifier(table)} "
            f"ORDER BY {_quote_identifier(column)}"
        ).fetchall()
        versions[table] = [str(row[0]) for row in rows]
    return versions


def build_inventory(database_path: str | Path) -> dict[str, Any]:
    """Inspect a SQLite database opened in read-only/query-only mode."""
    source = Path(database_path).expanduser().resolve()
    if not source.is_file():
        raise FileNotFoundError(f"SQLite database does not exist: {source}")

    connection_uri = f"{source.as_uri()}?mode=ro"
    connection = sqlite3.connect(connection_uri, uri=True)
    connection.row_factory = sqlite3.Row

    try:
        connection.execute("PRAGMA query_only = ON")
        connection.execute("PRAGMA busy_timeout = 5000")

        objects = [
            {
                "type": str(row["type"]),
                "name": str(row["name"]),
                "table": str(row["tbl_name"]),
                "sql": str(row["sql"] or ""),
            }
            for row in connection.execute(
                """
                SELECT type, name, tbl_name, sql
                FROM sqlite_master
                WHERE type IN ('table', 'index', 'trigger', 'view')
                  AND name NOT LIKE 'sqlite_%'
                ORDER BY type, name
                """
            )
        ]
        schema_digest = hashlib.sha256(_canonical_json(objects)).hexdigest()
        table_names = {
            item["name"] for item in objects if item["type"] == "table"
        }

        tables: list[dict[str, Any]] = []
        for table in sorted(table_names):
            columns = _table_columns(connection, table)
            row_count, row_checksum = _hash_table_rows(
                connection, table, columns
            )
            table_objects = [
                item
                for item in objects
                if item["table"] == table and item["type"] == "trigger"
            ]
            create_sql = next(
                (
                    item["sql"]
                    for item in objects
                    if item["type"] == "table" and item["name"] == table
                ),
                "",
            )
            tables.append(
                {
                    "name": table,
                    "create_sql": create_sql,
                    "columns": columns,
                    "indexes": _table_indexes(connection, table),
                    "foreign_keys": _foreign_keys(connection, table),
                    "triggers": sorted(
                        item["name"] for item in table_objects
                    ),
                    "row_count": row_count,
                    "rows_sha256": row_checksum,
                }
            )

        quick_check = [
            str(row[0]) for row in connection.execute("PRAGMA quick_check")
        ]
        fk_count = 0
        fk_samples: list[dict[str, Any]] = []
        for row in connection.execute("PRAGMA foreign_key_check"):
            fk_count += 1
            if len(fk_samples) < 100:
                fk_samples.append(
                    {
                        "table": str(row[0]),
                        "rowid": row[1],
                        "referenced_table": str(row[2]),
                        "foreign_key_id": int(row[3]),
                    }
                )

        sequence_state: list[dict[str, Any]] = []
        if "sqlite_sequence" in {
            str(row[0])
            for row in connection.execute(
                "SELECT name FROM sqlite_master WHERE type='table'"
            )
        }:
            sequence_state = [
                {"table": str(row[0]), "sequence": int(row[1])}
                for row in connection.execute(
                    "SELECT name, seq FROM sqlite_sequence ORDER BY name"
                )
            ]

        return {
            "format": FORMAT,
            "source": {"filename": source.name},
            "sqlite": {
                "library_version": sqlite3.sqlite_version,
                "schema_version": int(
                    connection.execute("PRAGMA schema_version").fetchone()[0]
                ),
                "user_version": int(
                    connection.execute("PRAGMA user_version").fetchone()[0]
                ),
                "quick_check": quick_check,
                "foreign_key_violation_count": fk_count,
                "foreign_key_violation_samples": fk_samples,
            },
            "migration_versions": _migration_versions(
                connection, table_names
            ),
            "autoincrement_sequences": sequence_state,
            "schema_objects": objects,
            "schema_sha256": schema_digest,
            "tables": tables,
            "summary": {
                "table_count": len(tables),
                "total_rows": sum(table["row_count"] for table in tables),
                "integrity_ok": quick_check == ["ok"],
                "foreign_keys_ok": fk_count == 0,
            },
        }
    finally:
        connection.close()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Read-only BENApp SQLite schema, migration, row-count and "
            "aggregate checksum inventory."
        )
    )
    parser.add_argument("database", help="Path to a copied BEN SQLite database.")
    parser.add_argument(
        "--output",
        help="Optional JSON report path. Defaults to stdout.",
    )
    args = parser.parse_args(argv)

    source = Path(args.database).expanduser().resolve()
    target = Path(args.output).expanduser() if args.output else None
    if target is not None:
        resolved_target = target.resolve()
        same_file = resolved_target == source
        if not same_file and resolved_target.exists():
            same_file = resolved_target.samefile(source)
        if same_file:
            print("Inventory output must not overwrite the source database.", file=sys.stderr)
            return 2

    try:
        report = build_inventory(source)
    except (OSError, sqlite3.Error, TypeError, ValueError) as error:
        print(f"SQLite inventory failed: {error}", file=sys.stderr)
        return 2

    rendered = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if target is not None:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(rendered, encoding="utf-8")
    else:
        sys.stdout.write(rendered)

    return 0 if (
        report["summary"]["integrity_ok"]
        and report["summary"]["foreign_keys_ok"]
    ) else 1


if __name__ == "__main__":
    raise SystemExit(main())
