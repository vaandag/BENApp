#!/usr/bin/env python3
"""Rollback-only PostgreSQL import rehearsal for BENApp SQLite migration.

The script inserts transformed source rows into an isolated, empty PostgreSQL
rehearsal database inside one transaction, validates target row counts and
constraints, then ALWAYS rolls the transaction back. It is not a production
importer and never commits application data.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import sqlite3
import sys
from pathlib import Path
from typing import Any, Mapping

from alembic.config import Config
from alembic.script import ScriptDirectory
from sqlalchemy import Integer, func, insert, select, text
from sqlalchemy.engine import make_url
from sqlalchemy.ext.asyncio import create_async_engine

from app.models import Base
try:
    from scripts.sqlite_inventory import build_inventory
    from scripts.sqlite_row_transform import (
        RowTransformError,
        transform_avatar_media_asset_row,
        transform_source_row,
    )
    from scripts.sqlite_transform_dry_run import (
        _conditional_skip_reason,
        _parse_as_of,
        _target_dependency_order,
        build_transform_dry_run,
    )
except ModuleNotFoundError:
    from sqlite_inventory import build_inventory
    from sqlite_row_transform import (
        RowTransformError,
        transform_avatar_media_asset_row,
        transform_source_row,
    )
    from sqlite_transform_dry_run import (
        _conditional_skip_reason,
        _parse_as_of,
        _target_dependency_order,
        build_transform_dry_run,
    )

EXPECTED_REHEARSAL_DATABASE = "benapp_migration_rehearsal"
CONTRACT_PATH = Path(__file__).resolve().parents[1] / "sqlite_postgres_import_contract.json"


def _quote_identifier(value: str) -> str:
    return '"' + value.replace('"', '""') + '"'


def _load_json(path: str | Path) -> dict[str, Any]:
    value = json.loads(Path(path).expanduser().read_text(encoding="utf-8"))
    if not isinstance(value, dict):
        raise ValueError(f"Evidence file must contain a JSON object: {Path(path).name}")
    return value


def _expected_alembic_heads() -> set[str]:
    config = Config(str(Path(__file__).resolve().parents[1] / "alembic.ini"))
    return set(ScriptDirectory.from_config(config).get_heads())


def _source_select(connection: sqlite3.Connection, table: str) -> str:
    columns = connection.execute(
        f"PRAGMA table_xinfo({_quote_identifier(table)})"
    ).fetchall()
    primary_key = sorted(
        (
            (int(row["pk"]), str(row["name"]))
            for row in columns
            if int(row["pk"]) > 0
        ),
        key=lambda item: item[0],
    )
    order_by = ""
    if primary_key:
        order_by = " ORDER BY " + ", ".join(
            _quote_identifier(item[1]) for item in primary_key
        )
    return f"SELECT * FROM {_quote_identifier(table)}{order_by}"


async def _target_counts(connection: Any, target_names: set[str]) -> dict[str, int]:
    result: dict[str, int] = {}
    for name in sorted(target_names):
        table = Base.metadata.tables[name]
        result[name] = int(
            await connection.scalar(select(func.count()).select_from(table)) or 0
        )
    return result


async def _insert_batch(
    connection: Any,
    target_name: str,
    rows: list[dict[str, Any]],
    inserted_counts: dict[str, int],
) -> None:
    if not rows:
        return
    table = Base.metadata.tables[target_name]
    await connection.execute(insert(table), rows)
    inserted_counts[target_name] = inserted_counts.get(target_name, 0) + len(rows)
    rows.clear()


async def _assert_target_database(connection: Any, target_database: str) -> str:
    actual_database = str(await connection.scalar(text("SELECT current_database()")))
    if actual_database != EXPECTED_REHEARSAL_DATABASE or actual_database != target_database:
        raise ValueError(
            f"Refusing PostgreSQL target database {actual_database!r}; "
            f"only {EXPECTED_REHEARSAL_DATABASE!r} is accepted."
        )

    extensions = set(
        (await connection.execute(text("SELECT extname FROM pg_extension"))).scalars()
    )
    if "postgis" not in extensions:
        raise ValueError("The isolated PostgreSQL target does not have PostGIS enabled.")

    expected_heads = _expected_alembic_heads()
    actual_heads = set(
        (
            await connection.execute(
                text("SELECT version_num FROM alembic_version")
            )
        ).scalars()
    )
    if actual_heads != expected_heads:
        raise ValueError(
            f"PostgreSQL Alembic revision does not match the repository heads: "
            f"expected={sorted(expected_heads)}, actual={sorted(actual_heads)}"
        )
    return ",".join(sorted(actual_heads))


async def run_postgres_import_rehearsal(
    database_path: str | Path,
    *,
    inventory: dict[str, Any],
    structural_report: dict[str, Any],
    column_audit: dict[str, Any],
    value_report: dict[str, Any],
    media_report: dict[str, Any],
    as_of: str,
    target_url: str,
    acknowledge_isolated_target: bool,
    batch_size: int = 500,
    contract: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Insert into an isolated PostgreSQL transaction and always roll back."""
    if not acknowledge_isolated_target:
        raise ValueError("Explicit acknowledgement of the isolated PostgreSQL target is required.")
    if batch_size < 1 or batch_size > 10000:
        raise ValueError("batch_size must be between 1 and 10000.")

    parsed_url = make_url(target_url)
    if parsed_url.drivername != "postgresql+asyncpg":
        raise ValueError("The rehearsal target must use the postgresql+asyncpg driver.")
    if parsed_url.database != EXPECTED_REHEARSAL_DATABASE:
        raise ValueError(
            f"Refusing target URL; database name must be {EXPECTED_REHEARSAL_DATABASE!r}."
        )
    allowed_hosts = {"127.0.0.1", "localhost", "::1", "postgres"}
    if parsed_url.host not in allowed_hosts:
        raise ValueError(
            "Refusing remote PostgreSQL host; rollback rehearsal is restricted to local or CI containers."
        )

    source = Path(database_path).expanduser().resolve(strict=True)
    selected_contract = contract or json.loads(
        CONTRACT_PATH.read_text(encoding="utf-8")
    )
    dry_run = build_transform_dry_run(
        source,
        inventory=inventory,
        structural_report=structural_report,
        column_audit=column_audit,
        value_report=value_report,
        media_report=media_report,
        as_of=as_of,
        contract=selected_contract,
        batch_size=batch_size,
    )
    if dry_run.get("dry_run_passed") is not True:
        raise ValueError("SQLite transform dry-run did not pass; PostgreSQL rehearsal is blocked.")

    mappings = selected_contract.get("mappings", [])
    ordered_sources, dependency_cycles = _target_dependency_order(mappings)
    if dependency_cycles:
        raise ValueError("Target foreign-key dependency cycle blocks PostgreSQL rehearsal.")

    target_names = {item["target"] for item in mappings}
    target_names.update(
        item["table"]
        for item in selected_contract.get("target", {}).get("target_only_tables", [])
    )
    if not target_names.issubset(Base.metadata.tables):
        missing = sorted(target_names - set(Base.metadata.tables))
        raise ValueError(f"Target ORM metadata is missing tables: {missing}")

    source = source.resolve(strict=True)
    source_connection = sqlite3.connect(f"{source.as_uri()}?mode=ro", uri=True)
    source_connection.row_factory = sqlite3.Row
    source_connection.execute("PRAGMA query_only = ON")
    source_connection.execute("PRAGMA busy_timeout = 5000")
    source_connection.execute("BEGIN")

    engine = create_async_engine(
        target_url,
        pool_pre_ping=True,
        pool_size=1,
        max_overflow=0,
    )
    inserted_counts: dict[str, int] = {}
    table_reports: list[dict[str, Any]] = []
    target_revision = ""
    target_rows_before: dict[str, int] = {}
    target_rows_after_insert: dict[str, int] = {}
    target_rows_after_rollback: dict[str, int] = {}
    derived_avatar_rows = 0
    total_source_rows = 0
    total_skipped_rows = 0
    transaction_rolled_back = False

    try:
        async with engine.connect() as connection:
            transaction = await connection.begin()
            try:
                target_revision = await _assert_target_database(
                    connection, parsed_url.database or ""
                )
                await connection.execute(text("SELECT pg_advisory_xact_lock(114513, 1)"))

                preparer = connection.dialect.identifier_preparer
                for name in sorted(target_names):
                    qualified_name = (
                        f"{preparer.quote_schema('public')}.{preparer.quote(name)}"
                    )
                    await connection.exec_driver_sql(
                        f"LOCK TABLE {qualified_name} IN ACCESS EXCLUSIVE MODE"
                    )

                target_rows_before = await _target_counts(connection, target_names)
                nonempty = {
                    name: count for name, count in target_rows_before.items() if count != 0
                }
                if nonempty:
                    raise ValueError(
                        "The isolated PostgreSQL rehearsal target must be empty; "
                        f"non-empty tables={sorted(nonempty)}"
                    )

                for source_table in ordered_sources:
                    mapping = next(
                        item for item in mappings if item["source"] == source_table
                    )
                    target_table = mapping["target"]
                    source_stats: dict[str, Any] = {
                        "source_table": source_table,
                        "target_table": target_table,
                        "rows_seen": 0,
                        "rows_inserted": 0,
                        "rows_skipped": 0,
                        "skip_reasons": {},
                    }
                    cursor = source_connection.execute(
                        _source_select(source_connection, source_table)
                    )
                    buffer: list[dict[str, Any]] = []

                    while batch := cursor.fetchmany(batch_size):
                        for sqlite_row in batch:
                            row = dict(sqlite_row)
                            source_stats["rows_seen"] += 1
                            total_source_rows += 1
                            skip_reason = _conditional_skip_reason(
                                source_table, row,
                                as_of=_parse_as_of(as_of),
                            )
                            if skip_reason is not None:
                                source_stats["rows_skipped"] += 1
                                source_stats["skip_reasons"][skip_reason] = (
                                    source_stats["skip_reasons"].get(skip_reason, 0) + 1
                                )
                                total_skipped_rows += 1
                                continue

                            transformed_target, transformed = transform_source_row(
                                source_table,
                                row,
                                contract=selected_contract,
                                media_report=media_report,
                            )
                            if transformed_target != target_table:
                                raise RowTransformError(
                                    f"Transformed target differs from contract for {source_table}."
                                )
                            buffer.append(transformed)
                            source_stats["rows_inserted"] += 1
                            if len(buffer) >= batch_size:
                                await _insert_batch(
                                    connection, target_table, buffer, inserted_counts
                                )

                    await _insert_batch(
                        connection, target_table, buffer, inserted_counts
                    )

                    if source_table == "media_moderation_assets":
                        user_cursor = source_connection.execute(
                            _source_select(source_connection, "users")
                        )
                        avatar_buffer: list[dict[str, Any]] = []
                        while user_batch := user_cursor.fetchmany(batch_size):
                            for sqlite_user in user_batch:
                                avatar_row = transform_avatar_media_asset_row(
                                    dict(sqlite_user), media_report=media_report
                                )
                                if avatar_row is None:
                                    continue
                                avatar_buffer.append(avatar_row)
                                derived_avatar_rows += 1
                                if len(avatar_buffer) >= batch_size:
                                    await _insert_batch(
                                        connection,
                                        "media_assets",
                                        avatar_buffer,
                                        inserted_counts,
                                    )
                        await _insert_batch(
                            connection,
                            "media_assets",
                            avatar_buffer,
                            inserted_counts,
                        )

                    table_reports.append(source_stats)

                await connection.execute(text("SET CONSTRAINTS ALL IMMEDIATE"))
                target_rows_after_insert = await _target_counts(
                    connection, target_names
                )
                expected_counts = {
                    name: inserted_counts.get(name, 0) for name in target_names
                }
                if target_rows_after_insert != expected_counts:
                    raise ValueError(
                        "PostgreSQL rehearsal row counts differ from inserted batches."
                    )

                await transaction.rollback()
                transaction_rolled_back = True
                target_rows_after_rollback = await _target_counts(
                    connection, target_names
                )
                persisted = {
                    name: count
                    for name, count in target_rows_after_rollback.items()
                    if count != 0
                }
                if persisted:
                    raise RuntimeError(
                        "PostgreSQL rows remained after the rollback: "
                        f"{sorted(persisted)}"
                    )
            except Exception:
                if transaction.is_active:
                    await transaction.rollback()
                raise
    finally:
        source_connection.close()
        await engine.dispose()

    sequence_advance_required = _sequence_advance_required(
        mappings, inventory, selected_contract
    )
    return {
        "format": "benapp-sqlite-postgres-import-rehearsal/v1",
        "target_database": EXPECTED_REHEARSAL_DATABASE,
        "target_alembic_revision": target_revision,
        "sqlite_transform_dry_run_passed": dry_run["dry_run_passed"],
        "target_tables_verified_empty_before": len(target_rows_before),
        "source_rows_seen": total_source_rows,
        "source_rows_skipped_by_policy": total_skipped_rows,
        "rows_inserted_inside_transaction": sum(inserted_counts.values()),
        "rows_inserted_by_target": dict(sorted(inserted_counts.items())),
        "derived_avatar_media_rows": derived_avatar_rows,
        "target_rows_after_insert": target_rows_after_insert,
        "transaction_rolled_back": transaction_rolled_back,
        "target_rows_after_rollback": target_rows_after_rollback,
        "target_rows_persisted": any(target_rows_after_rollback.values()),
        "sequence_advance_required_for_preserved_ids": sequence_advance_required,
        "generated_media_asset_sequence_may_advance": inserted_counts.get("media_assets", 0) > 0,
        "media_files_copied": False,
        "records_committed": False,
        "row_values_exported": False,
        "rehearsal_ready": False,
        "tables": table_reports,
    }


def _sequence_advance_required(
    mappings: list[dict[str, Any]],
    inventory: dict[str, Any],
    contract: Mapping[str, Any],
) -> list[str]:
    source_tables = {
        item.get("name"): item
        for item in inventory.get("tables", [])
        if isinstance(item, dict)
    }
    renames = contract.get("column_renames", {})
    result: list[str] = []
    for mapping in mappings:
        source_table = mapping["source"]
        target_name = mapping["target"]
        source_info = source_tables.get(source_table, {})
        source_primary = {
            column.get("name")
            for column in source_info.get("columns", [])
            if int(column.get("primary_key_order", 0)) > 0
        }
        target_table = Base.metadata.tables[target_name]
        target_auto_primary = {
            column.name
            for column in target_table.primary_key.columns
            if isinstance(column.type, Integer) and column.autoincrement is not False
        }
        mapped_primary = {
            renames.get(source_table, {}).get(name, name)
            for name in source_primary
        }
        if mapped_primary & target_auto_primary:
            result.append(target_name)
    return sorted(set(result))


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Run a rollback-only SQLite-to-PostgreSQL rehearsal against an empty isolated database."
    )
    parser.add_argument("database", help="Offline, transactionally consistent SQLite snapshot.")
    parser.add_argument("--acknowledge-offline-backup", action="store_true")
    parser.add_argument("--acknowledge-isolated-target", action="store_true")
    parser.add_argument("--target-url", required=True, help="Explicit postgresql+asyncpg URL for benapp_migration_rehearsal only.")
    parser.add_argument("--inventory", required=True)
    parser.add_argument("--structural-report", required=True)
    parser.add_argument("--column-audit", required=True)
    parser.add_argument("--value-report", required=True)
    parser.add_argument("--media-report", required=True)
    parser.add_argument("--as-of", required=True)
    parser.add_argument("--batch-size", type=int, default=500)
    parser.add_argument("--output")
    args = parser.parse_args(argv)

    if not args.acknowledge_offline_backup or not args.acknowledge_isolated_target:
        print("Offline-backup and isolated-target acknowledgements are both required.", file=sys.stderr)
        return 2

    source = Path(args.database).expanduser().resolve()
    evidence_paths = [
        Path(args.inventory).expanduser().resolve(),
        Path(args.structural_report).expanduser().resolve(),
        Path(args.column_audit).expanduser().resolve(),
        Path(args.value_report).expanduser().resolve(),
        Path(args.media_report).expanduser().resolve(),
    ]
    target = Path(args.output).expanduser().resolve() if args.output else None
    if target is not None and (target == source or target in evidence_paths):
        print("Report output must not overwrite the database or evidence inputs.", file=sys.stderr)
        return 2

    try:
        report = asyncio.run(
            run_postgres_import_rehearsal(
                source,
                inventory=_load_json(evidence_paths[0]),
                structural_report=_load_json(evidence_paths[1]),
                column_audit=_load_json(evidence_paths[2]),
                value_report=_load_json(evidence_paths[3]),
                media_report=_load_json(evidence_paths[4]),
                as_of=args.as_of,
                target_url=args.target_url,
                acknowledge_isolated_target=args.acknowledge_isolated_target,
                batch_size=args.batch_size,
            )
        )
    except Exception as error:
        print(
            f"PostgreSQL import rehearsal failed ({type(error).__name__}).",
            file=sys.stderr,
        )
        return 2

    rendered = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if target is None:
        sys.stdout.write(rendered)
    else:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(rendered, encoding="utf-8")
    return 0 if report["transaction_rolled_back"] and not report["target_rows_persisted"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
