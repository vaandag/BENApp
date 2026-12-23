#!/usr/bin/env python3
"""Guarded, one-shot SQLite-to-PostgreSQL importer for BENApp rehearsal.

The command only accepts an explicitly acknowledged offline SQLite backup,
verified value/media evidence, an empty Alembic-current staging database, and
an explicit BEN_IMPORT_TARGET_URL. It never reads BEN_DATABASE_URL. Database
writes are one transaction; newly copied media files are removed on rollback.
"""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import json
import os
import re
import sqlite3
import sys
import tempfile
from datetime import UTC, datetime
from pathlib import Path
from typing import Any, Mapping

from alembic.config import Config
from alembic.script import ScriptDirectory
from sqlalchemy import BigInteger, Integer, func, select, text
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.engine import URL, make_url
from sqlalchemy.ext.asyncio import AsyncConnection, create_async_engine

from app.models import Base
from scripts.sqlite_inventory import build_inventory
from scripts.sqlite_row_transform import (
    RowTransformError,
    _media_context,
    transform_avatar_media_asset_row,
    transform_source_row,
)
from scripts.sqlite_transform_dry_run import (
    _conditional_skip_reason,
    build_transform_dry_run,
)


IMPORT_FORMAT = "benapp-sqlite-postgres-import/v1"
CONTRACT_PATH = Path(__file__).resolve().parents[1] / "sqlite_postgres_import_contract.json"
ROOT_ARGUMENTS = {
    "approved_media": "approved_media_root",
    "quarantine_media": "quarantine_media_root",
    "legacy_media": "legacy_media_root",
    "avatars": "avatars_root",
}
LOCAL_DATABASE_HOSTS = {
    "localhost",
    "127.0.0.1",
    "::1",
    "postgres",
    "db",
    "host.docker.internal",
}


class ImportSafetyError(RuntimeError):
    """The requested import does not meet a safety or integrity gate."""


def _json_sha256(value: Mapping[str, Any]) -> str:
    rendered = json.dumps(
        value, ensure_ascii=False, sort_keys=True, separators=(",", ":")
    ).encode("utf-8")
    return hashlib.sha256(rendered).hexdigest()


def _validate_target_url(raw_url: str, *, allow_remote: bool = False) -> URL:
    if not raw_url.strip():
        raise ImportSafetyError("BEN_IMPORT_TARGET_URL is empty.")
    try:
        parsed = make_url(raw_url)
    except Exception as error:
        raise ImportSafetyError("The staging target URL is invalid.") from error

    host = (parsed.host or "").lower().rstrip(".")
    database = (parsed.database or "").lower()
    if not host or not database:
        raise ImportSafetyError("The staging target URL must include a host and database name.")
    if (
        host == "bicanem.store"
        or host.endswith(".bicanem.store")
        or "prod" in host
        or "prod" in database
        or database == "ben"
    ):
        raise ImportSafetyError("Production-looking PostgreSQL targets are blocked.")

    staging_markers = ("staging", "stage", "sandbox", "test", "dev", "rehearsal")
    if not any(marker in database for marker in staging_markers):
        raise ImportSafetyError(
            "The target database name must explicitly identify staging, sandbox, test, dev or rehearsal."
        )
    if host not in LOCAL_DATABASE_HOSTS and not allow_remote:
        raise ImportSafetyError(
            "Remote targets require --allow-remote-staging-target."
        )

    if parsed.drivername in {"postgres", "postgresql"}:
        parsed = parsed.set(drivername="postgresql+asyncpg")
    if parsed.drivername != "postgresql+asyncpg":
        raise ImportSafetyError("The importer requires a PostgreSQL asyncpg target URL.")
    return parsed


def _safe_source_file(root: Path, filename: str) -> Path:
    if Path(filename).name != filename or "/" in filename or "\\" in filename:
        raise ImportSafetyError("A preflight media filename is not a safe basename.")
    if root.is_symlink():
        raise ImportSafetyError("A configured source media root must not be a symlink.")
    base = root.resolve(strict=True)
    source = root / filename
    if source.is_symlink():
        raise ImportSafetyError("A source media file must not be a symlink.")
    resolved = source.resolve(strict=True)
    try:
        resolved.relative_to(base)
    except ValueError as error:
        raise ImportSafetyError("A source media file escapes its configured root.") from error
    if not resolved.is_file():
        raise ImportSafetyError("A verified source media path is not a regular file.")
    return resolved


def _media_destination(root: Path, item: Mapping[str, Any]) -> Path:
    stored_name = item.get("stored_name")
    if not isinstance(stored_name, str) or Path(stored_name).name != stored_name:
        raise ImportSafetyError("A media plan has an unsafe target filename.")
    if item.get("kind") not in {"media", "avatar"}:
        raise ImportSafetyError("A media plan has an unknown file kind.")
    if item.get("kind") == "avatar" or item.get("status") == "approved":
        return root / stored_name
    if item.get("status") in {"pending", "rejected"}:
        return root / ".quarantine" / stored_name
    raise ImportSafetyError("A media plan has an unsupported moderation status.")


def _hash_file(path: Path) -> tuple[int, str]:
    digest = hashlib.sha256()
    size = 0
    with path.open("rb") as stream:
        while chunk := stream.read(1024 * 1024):
            size += len(chunk)
            digest.update(chunk)
    return size, digest.hexdigest()


def _copy_one_media(
    source: Path,
    destination: Path,
    *,
    expected_size: int,
    expected_sha256: str,
) -> bool:
    """Copy through a same-directory temporary file; return True if newly created."""
    if destination.is_symlink():
        raise ImportSafetyError("A target media destination must not be a symlink.")
    if destination.exists():
        size, digest = _hash_file(destination)
        if size == expected_size and digest == expected_sha256:
            return False
        raise ImportSafetyError("An existing target media file differs from verified source evidence.")

    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.parent.is_symlink():
        raise ImportSafetyError("A target media directory must not be a symlink.")
    fd, temporary_name = tempfile.mkstemp(
        prefix=".ben-import-", suffix=".tmp", dir=destination.parent
    )
    temporary = Path(temporary_name)
    try:
        digest = hashlib.sha256()
        copied_size = 0
        with os.fdopen(fd, "wb") as output, source.open("rb") as input_file:
            while chunk := input_file.read(1024 * 1024):
                output.write(chunk)
                digest.update(chunk)
                copied_size += len(chunk)
            output.flush()
            os.fsync(output.fileno())
        if copied_size != expected_size or digest.hexdigest() != expected_sha256:
            raise ImportSafetyError("A source media file changed after preflight.")
        try:
            os.link(temporary, destination)
        except FileExistsError:
            size, existing_hash = _hash_file(destination)
            if size != expected_size or existing_hash != expected_sha256:
                raise ImportSafetyError("A concurrent target media file has different content.")
            return False
        return True
    finally:
        temporary.unlink(missing_ok=True)


def _copy_verified_media(
    media_report: Mapping[str, Any],
    source_roots: Mapping[str, Path],
    target_root: Path,
) -> tuple[list[Path], int]:
    if media_report.get("preflight_passed") is not True:
        raise ImportSafetyError("A passing physical media preflight report is required.")
    scanned = set(media_report.get("media_roots_scanned", []))
    if scanned != set(source_roots):
        raise ImportSafetyError("Configured media roots differ from the preflight evidence.")
    if target_root.is_symlink():
        raise ImportSafetyError("The target media root must not be a symlink.")
    target_root.mkdir(parents=True, exist_ok=True)
    target = target_root.resolve(strict=True)
    for source_root in source_roots.values():
        source = source_root.resolve(strict=True)
        if source == target or source in target.parents or target in source.parents:
            raise ImportSafetyError("Target media storage must be separate from all source roots.")

    created: list[Path] = []
    reused = 0
    try:
        for item in media_report.get("planned_files", []):
            root_label = item.get("source_root")
            if root_label not in source_roots:
                raise ImportSafetyError("A media plan references an unconfigured source root.")
            source = _safe_source_file(source_roots[root_label], item.get("legacy_filename", ""))
            destination = _media_destination(target, item)
            made = _copy_one_media(
                source,
                destination,
                expected_size=item.get("byte_size"),
                expected_sha256=item.get("sha256", ""),
            )
            if made:
                created.append(destination)
            else:
                reused += 1
        return created, reused
    except Exception:
        for path in reversed(created):
            path.unlink(missing_ok=True)
        raise




async def _flush_row_buffers(
    connection: AsyncConnection,
    buffers: dict[tuple[str, tuple[str, ...]], list[dict[str, Any]]],
) -> None:
    """Flush target rows before moving to the next FK-dependent source table."""
    for key, rows in list(buffers.items()):
        if rows:
            target_name, _signature = key
            await connection.execute(Base.metadata.tables[target_name].insert(), rows)
        buffers.pop(key, None)


def _self_referential_foreign_key_columns(table: Any) -> list[str]:
    return sorted(
        {
            foreign_key.parent.name
            for foreign_key in table.foreign_keys
            if foreign_key.column.table.name == table.name
        }
    )


def _target_row_pairs(
    source_table: str,
    target_table: Any,
    transformed: dict[str, Any],
    avatar_row: dict[str, Any] | None = None,
) -> list[tuple[Any, dict[str, Any]]]:
    """Route derived avatar assets to media_assets, never to the users table."""
    rows = [(target_table, transformed)]
    if source_table == "users" and avatar_row is not None:
        rows.append((Base.metadata.tables["media_assets"], avatar_row))
    return rows


def _current_alembic_heads() -> set[str]:
    config = Config(str(Path(__file__).resolve().parents[1] / "alembic.ini"))
    config.set_main_option(
        "script_location", str(Path(__file__).resolve().parents[1] / "alembic")
    )
    return set(ScriptDirectory.from_config(config).get_heads())


async def _assert_target_ready(
    connection: AsyncConnection,
    *,
    expected_heads: set[str],
    import_fingerprint: str,
) -> None:
    try:
        versions = set(
            (await connection.execute(text("SELECT version_num FROM alembic_version")))
            .scalars()
            .all()
        )
    except Exception as error:
        raise ImportSafetyError("The target is not an Alembic-initialized database.") from error
    if versions != expected_heads:
        raise ImportSafetyError("The target Alembic revision is not at the current migration head.")

    try:
        await connection.execute(text("SELECT PostGIS_Full_Version()"))
    except Exception as error:
        raise ImportSafetyError("PostGIS is not available on the target database.") from error

    run_table = Base.metadata.tables["legacy_import_runs"]
    existing_runs = await connection.scalar(select(func.count()).select_from(run_table))
    if existing_runs:
        prior = await connection.scalar(
            select(run_table.c.source_inventory_sha256).where(
                run_table.c.source_inventory_sha256 == import_fingerprint
            )
        )
        if prior:
            raise ImportSafetyError("This exact SQLite inventory has already been imported.")
        raise ImportSafetyError("The target already contains a legacy import audit record.")

    for table in Base.metadata.sorted_tables:
        if table.name == "legacy_import_runs":
            continue
        try:
            count = await connection.scalar(select(func.count()).select_from(table))
        except Exception as error:
            raise ImportSafetyError(
                f"Target table is missing or unreadable: {table.name}."
            ) from error
        if count:
            raise ImportSafetyError(
                f"Target table {table.name} is not empty; import requires a fresh staging database."
            )


def _source_root_arguments(args: argparse.Namespace) -> dict[str, Path]:
    roots: dict[str, Path] = {}
    for label, argument in ROOT_ARGUMENTS.items():
        value = getattr(args, argument)
        if not value:
            continue
        candidate = Path(value).expanduser()
        if candidate.is_symlink():
            raise ImportSafetyError(f"A source media root must not be a symlink: {label}.")
        roots[label] = candidate.resolve()
    if set(roots) != set(args.media_roots_scanned):
        raise ImportSafetyError("The provided source roots do not match the media preflight report.")
    for label, path in roots.items():
        if not path.is_dir():
            raise ImportSafetyError(f"The configured source root is not a directory: {label}.")
    return roots


def _reject_symlink_components(path: Path, *, label: str) -> None:
    absolute = Path(os.path.abspath(path.expanduser()))
    for candidate in (absolute, *absolute.parents):
        if candidate.exists() and candidate.is_symlink():
            raise ImportSafetyError(f"{label} must not contain a symlink path component.")




def _validate_target_media_root(
    path: Path,
    source_roots: Mapping[str, Path],
) -> Path:
    """Require a fresh, clearly non-production staging media directory."""
    _reject_symlink_components(path, label="The target media root")
    target = path.expanduser().resolve()
    marker_pattern = re.compile(
        r"(?:^|[-_.])(staging|stage|sandbox|test|testing|dev|development|rehearsal)(?:$|[-_.])",
        re.IGNORECASE,
    )
    if not any(marker_pattern.search(part) for part in target.parts):
        raise ImportSafetyError(
            "The target media path must visibly identify a staging, test, sandbox or rehearsal directory."
        )
    for label, source_root in source_roots.items():
        source = source_root.resolve(strict=True)
        if target == source or target in source.parents or source in target.parents:
            raise ImportSafetyError(
                f"The target media directory must be separate from source root {label}."
            )
    if target.exists() and (
        target.is_file()
        or any(
            candidate.is_symlink() or candidate.is_file()
            for candidate in target.rglob("*")
        )
    ):
        raise ImportSafetyError(
            "The target media directory must contain no existing files or symlinks before a one-time import."
        )
    return target


def _write_report(path: Path | None, report: Mapping[str, Any]) -> None:
    rendered = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if path is None:
        sys.stdout.write(rendered)
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(rendered, encoding="utf-8")
    os.replace(temporary, path)


async def _import_audit_record_exists(
    engine: Any,
    inventory_fingerprint: str,
) -> bool:
    """Check the commit marker after an uncertain connection/commit outcome."""
    audit_table = Base.metadata.tables["legacy_import_runs"]
    async with engine.connect() as connection:
        count = await connection.scalar(
            select(func.count())
            .select_from(audit_table)
            .where(audit_table.c.source_inventory_sha256 == inventory_fingerprint)
        )
    return bool(count)


async def _run_import(args: argparse.Namespace) -> dict[str, Any]:
    _reject_symlink_components(args.database, label="The SQLite backup path")
    source = args.database.expanduser().resolve(strict=True)
    if not source.is_file():
        raise ImportSafetyError("The SQLite input must be a regular offline backup file.")
    evidence_paths = [
        args.inventory,
        args.structural_report,
        args.column_audit,
        args.value_report,
        args.media_report,
    ]
    evidence = [
        json.loads(path.expanduser().resolve(strict=True).read_text(encoding="utf-8"))
        for path in evidence_paths
    ]
    inventory, structural, column_audit, value_report, media_report = evidence
    contract = json.loads(CONTRACT_PATH.read_text(encoding="utf-8"))
    if media_report.get("format") != "benapp-sqlite-media-preflight/v1":
        raise ImportSafetyError("Unsupported media preflight evidence format.")
    source_roots = _source_root_arguments(
        argparse.Namespace(
            **{
                **vars(args),
                "media_roots_scanned": media_report.get("media_roots_scanned", []),
            }
        )
    )
    target_root = _validate_target_media_root(
        args.target_media_root,
        source_roots,
    )
    evidence_fingerprint = _json_sha256(inventory)
    contract_fingerprint = _json_sha256(contract)

    media_context = _media_context(media_report)
    dry_run = build_transform_dry_run(
        source,
        inventory=inventory,
        structural_report=structural,
        column_audit=column_audit,
        value_report=value_report,
        media_report=media_report,
        as_of=args.as_of,
        contract=contract,
        batch_size=args.batch_size,
    )
    if dry_run.get("dry_run_passed") is not True:
        raise ImportSafetyError(
            "Transformation dry-run did not pass; inspect the sanitized preflight reports."
        )

    actual_inventory = build_inventory(source)
    if (
        actual_inventory.get("tables") != inventory.get("tables")
        or actual_inventory.get("summary") != inventory.get("summary")
        or actual_inventory.get("schema_sha256") != inventory.get("schema_sha256")
        or actual_inventory.get("sqlite") != inventory.get("sqlite")
    ):
        raise ImportSafetyError("SQLite inventory changed after the evidence reports were created.")

    if args.output is not None:
        output_path = Path(os.path.abspath(args.output.expanduser()))
        protected_files = [source, *(path.expanduser().resolve(strict=True) for path in evidence_paths)]
        protected_roots = [*source_roots.values(), target_root]
        if output_path in protected_files or any(
            output_path == root or root in output_path.parents
            for root in protected_roots
        ):
            raise ImportSafetyError(
                "The import report must not overwrite the SQLite backup, evidence or media files."
            )
        _reject_symlink_components(output_path, label="The import report path")

    raw_target_url = os.environ.get("BEN_IMPORT_TARGET_URL", "")
    target_url = _validate_target_url(
        raw_target_url, allow_remote=args.allow_remote_staging_target
    )
    expected_heads = _current_alembic_heads()
    engine = create_async_engine(target_url, pool_pre_ping=True)
    copied_files: list[Path] = []
    reused_files = 0
    imported_rows = 0
    try:
        before = source.stat()
        sqlite_connection = sqlite3.connect(
            f"{source.as_uri()}?mode=ro", uri=True
        )
        sqlite_connection.row_factory = sqlite3.Row
        try:
            sqlite_connection.execute("PRAGMA query_only = ON")
            sqlite_connection.execute("PRAGMA busy_timeout = 5000")
            sqlite_connection.execute("BEGIN")

            async with engine.begin() as connection:
                # Serialize import attempts and hold every target table stable while
                # media and rows are staged in this one transaction.
                await connection.execute(text("SELECT pg_advisory_xact_lock(114513, 2)"))
                preparer = connection.dialect.identifier_preparer
                for table in Base.metadata.sorted_tables:
                    qualified_table = (
                        f"{preparer.quote_schema('public')}.{preparer.quote(table.name)}"
                    )
                    await connection.exec_driver_sql(
                        f"LOCK TABLE {qualified_table} IN ACCESS EXCLUSIVE MODE"
                    )
                await _assert_target_ready(
                    connection,
                    expected_heads=expected_heads,
                    import_fingerprint=evidence_fingerprint,
                )
                copied_files, reused_files = _copy_verified_media(
                    media_report, source_roots, target_root
                )
                buffers: dict[tuple[str, tuple[str, ...]], list[dict[str, Any]]] = {}
                deferred_self_references: list[dict[str, Any]] = []
                self_reference_columns: dict[str, list[str]] = {}
                await connection.execute(
                    text(
                        """
                        CREATE TEMP TABLE benapp_self_fk_refs (
                            table_name TEXT NOT NULL,
                            row_id BIGINT NOT NULL,
                            column_name TEXT NOT NULL,
                            target_id BIGINT NOT NULL,
                            PRIMARY KEY (table_name, row_id, column_name)
                        ) ON COMMIT DROP
                        """
                    )
                )
                timestamp = datetime.fromisoformat(
                    args.as_of.strip().replace("Z", "+00:00")
                ).astimezone(UTC)
                ordered_sources = dry_run.get("dependency_order", [])
                mapping_by_source = {
                    item["source"]: item for item in contract["mappings"]
                }

                for source_table in ordered_sources:
                    mapping = mapping_by_source[source_table]
                    target_table = Base.metadata.tables[mapping["target"]]
                    cursor = sqlite_connection.execute(
                        'SELECT * FROM "' + source_table.replace('"', '""') + '"'
                    )
                    while batch := cursor.fetchmany(args.batch_size):
                        for source_record in batch:
                            row = dict(source_record)
                            if _conditional_skip_reason(
                                source_table, row, as_of=timestamp
                            ) is not None:
                                continue
                            try:
                                target_name, transformed = transform_source_row(
                                    source_table,
                                    row,
                                    contract=contract,
                                    media_report=media_report,
                                    media_context=media_context,
                                )
                                if target_name != target_table.name:
                                    raise RowTransformError(
                                        "Transformed target table differs from the contract."
                                    )
                                avatar = None
                                if source_table == "users":
                                    avatar = transform_avatar_media_asset_row(
                                        row, media_report=media_report, media_context=media_context
                                    )
                                rows_to_insert = _target_row_pairs(
                                    source_table, target_table, transformed, avatar
                                )
                                self_columns = self_reference_columns.setdefault(
                                    target_table.name,
                                    _self_referential_foreign_key_columns(target_table),
                                )
                                for destination_table, values in rows_to_insert:
                                    if self_columns and destination_table is target_table:
                                        primary_keys = list(destination_table.primary_key.columns)
                                        if len(primary_keys) != 1:
                                            raise ImportSafetyError(
                                                "Self-referencing tables require one explicit primary key."
                                            )
                                        primary_key = primary_keys[0]
                                        if not isinstance(primary_key.type, (Integer, BigInteger)):
                                            raise ImportSafetyError(
                                                "Self-referencing table primary keys must be integers."
                                            )
                                        for column_name in self_columns:
                                            referenced_id = values.get(column_name)
                                            if referenced_id is not None:
                                                deferred_self_references.append(
                                                    {
                                                        "table_name": destination_table.name,
                                                        "row_id": values[primary_key.name],
                                                        "column_name": column_name,
                                                        "target_id": referenced_id,
                                                    }
                                                )
                                                values[column_name] = None
                                    if deferred_self_references and len(deferred_self_references) >= args.batch_size:
                                        await connection.execute(
                                            text(
                                                """
                                                INSERT INTO benapp_self_fk_refs
                                                    (table_name, row_id, column_name, target_id)
                                                VALUES
                                                    (:table_name, :row_id, :column_name, :target_id)
                                                """
                                            ),
                                            deferred_self_references,
                                        )
                                        deferred_self_references.clear()
                                    signature = tuple(sorted(values))
                                    key = (destination_table.name, signature)
                                    buffer = buffers.setdefault(key, [])
                                    buffer.append(values)
                                    imported_rows += 1
                                    if len(buffer) >= args.batch_size:
                                        await connection.execute(
                                            destination_table.insert(), buffer
                                        )
                                        buffers[key] = []
                            except RowTransformError as error:
                                raise ImportSafetyError(
                                    f"Source rows changed or transform failed in {source_table}."
                                ) from error

                    # Flush every target produced by this source table. In particular,
                    # users and derived avatar media must be visible before dependent
                    # sessions, memories, messages and social rows are inserted.
                    await _flush_row_buffers(connection, buffers)

                for (table_name, _signature), buffer in buffers.items():
                    if buffer:
                        await connection.execute(
                            Base.metadata.tables[table_name].insert(), buffer
                        )

                if deferred_self_references:
                    await connection.execute(
                        text(
                            """
                            INSERT INTO benapp_self_fk_refs
                                (table_name, row_id, column_name, target_id)
                            VALUES
                                (:table_name, :row_id, :column_name, :target_id)
                            """
                        ),
                        deferred_self_references,
                    )
                for table_name, columns in self_reference_columns.items():
                    for column_name in columns:
                        if not table_name.replace("_", "").isalnum() or not column_name.replace("_", "").isalnum():
                            raise ImportSafetyError("Unsafe self-reference mapping in target metadata.")
                        await connection.execute(
                            text(
                                f'UPDATE "{table_name}" AS target '
                                f'SET "{column_name}" = refs.target_id '
                                "FROM benapp_self_fk_refs AS refs "
                                "WHERE refs.table_name = :table_name "
                                "AND refs.column_name = :column_name "
                                f'AND target."{list(Base.metadata.tables[table_name].primary_key.columns)[0].name}" = refs.row_id'
                            ),
                            {"table_name": table_name, "column_name": column_name},
                        )

                if source.stat().st_size != before.st_size or source.stat().st_mtime_ns != before.st_mtime_ns:
                    raise ImportSafetyError("The SQLite backup changed while rows were being imported.")
                final_inventory = build_inventory(source)
                if (
                    final_inventory.get("tables") != inventory.get("tables")
                    or final_inventory.get("summary") != inventory.get("summary")
                    or final_inventory.get("schema_sha256") != inventory.get("schema_sha256")
                    or final_inventory.get("sqlite") != inventory.get("sqlite")
                ):
                    raise ImportSafetyError(
                        "The SQLite backup row fingerprints changed during the PostgreSQL import."
                    )

                expected_counts = dry_run.get("target_row_counts", {})
                for table_name, expected_count in expected_counts.items():
                    actual_count = await connection.scalar(
                        select(func.count()).select_from(Base.metadata.tables[table_name])
                    )
                    if actual_count != expected_count:
                        raise ImportSafetyError(
                            f"Imported row count does not match the dry-run plan for {table_name}."
                        )
                await connection.execute(text("SET CONSTRAINTS ALL IMMEDIATE"))

                for table in Base.metadata.sorted_tables:
                    primary_keys = list(table.primary_key.columns)
                    if len(primary_keys) != 1:
                        continue
                    primary_key = primary_keys[0]
                    if not isinstance(primary_key.type, (Integer, BigInteger)):
                        continue
                    if primary_key.autoincrement is False:
                        continue
                    sequence_name = await connection.scalar(
                        text(
                            "SELECT pg_get_serial_sequence(:table_name, :column_name)"
                        ),
                        {
                            "table_name": f"public.{table.name}",
                            "column_name": primary_key.name,
                        },
                    )
                    if not sequence_name:
                        continue
                    maximum = await connection.scalar(
                        select(func.max(primary_key)).select_from(table)
                    )
                    if maximum is not None:
                        await connection.execute(
                            text(
                                "SELECT setval(CAST(:sequence_name AS regclass), :maximum, true)"
                            ),
                            {"sequence_name": sequence_name, "maximum": maximum},
                        )

                await connection.execute(
                    Base.metadata.tables["legacy_import_runs"].insert(),
                    {
                        "source_inventory_sha256": evidence_fingerprint,
                        "source_schema_sha256": inventory["schema_sha256"],
                        "contract_sha256": contract_fingerprint,
                        "source_total_rows": inventory["summary"]["total_rows"],
                        "inserted_rows": imported_rows,
                        "skipped_rows": dry_run["rows_skipped_by_policy"],
                    },
                )
        finally:
            sqlite_connection.close()

    except Exception as error:
        if copied_files:
            try:
                committed_marker_exists = await _import_audit_record_exists(
                    engine, evidence_fingerprint
                )
            except Exception as status_error:
                # A lost connection during COMMIT leaves the transaction outcome
                # uncertain. Retaining verified files is safer than deleting media
                # that a committed database row may already reference.
                raise ImportSafetyError(
                    "PostgreSQL commit state could not be confirmed; verified media files were retained. "
                    "Inspect legacy_import_runs before retrying the import."
                ) from status_error
            if committed_marker_exists:
                raise ImportSafetyError(
                    "The import audit marker exists after an error; database rows may be committed. "
                    "Verified media files were retained. Inspect the staging target before retrying."
                ) from error
            for path in reversed(copied_files):
                path.unlink(missing_ok=True)
        raise
    finally:
        await engine.dispose()

    return {
        "format": IMPORT_FORMAT,
        "source_inventory_sha256": evidence_fingerprint,
        "source_schema_sha256": inventory["schema_sha256"],
        "contract_sha256": contract_fingerprint,
        "source_rows_seen": dry_run["source_rows_seen"],
        "records_imported": True,
        "records_inserted": imported_rows,
        "rows_skipped_by_policy": dry_run["rows_skipped_by_policy"],
        "media_files_copied": len(copied_files),
        "media_files_reused_after_hash_check": reused_files,
        "foreign_keys_checked": True,
        "postgresql_sequences_advanced": True,
        "postgresql_sequences_are_nontransactional": True,
        "sequence_gaps_may_remain_after_rollback": True,
        "postgis_available": True,
        "database_transaction_committed": True,
        "source_database_modified": False,
        "production_database_touched": False,
        "flutter_or_ui_changed": False,
        "rehearsal_ready": False,
        "note": "Import completed only to the explicitly supplied empty staging target; restore, parity and API acceptance remain separate gates.",
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Run a guarded one-time BENApp SQLite to PostgreSQL staging import."
    )
    parser.add_argument("database", type=Path, help="Transactionally consistent offline SQLite backup.")
    parser.add_argument("--acknowledge-offline-backup", action="store_true")
    parser.add_argument("--acknowledge-empty-staging-target", action="store_true")
    parser.add_argument("--acknowledge-media-copy", action="store_true")
    parser.add_argument("--inventory", type=Path, required=True)
    parser.add_argument("--structural-report", type=Path, required=True)
    parser.add_argument("--column-audit", type=Path, required=True)
    parser.add_argument("--value-report", type=Path, required=True)
    parser.add_argument("--media-report", type=Path, required=True)
    parser.add_argument("--approved-media-root", type=Path)
    parser.add_argument("--quarantine-media-root", type=Path)
    parser.add_argument("--legacy-media-root", type=Path)
    parser.add_argument("--avatars-root", type=Path)
    parser.add_argument("--target-media-root", type=Path, required=True)
    parser.add_argument("--as-of", required=True, help="Timezone-aware ISO-8601 cutoff.")
    parser.add_argument("--batch-size", type=int, default=500)
    parser.add_argument("--allow-remote-staging-target", action="store_true")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args(argv)

    if not (
        args.acknowledge_offline_backup
        and args.acknowledge_empty_staging_target
        and args.acknowledge_media_copy
    ):
        print(
            "Refusing import without explicit offline-backup, empty-staging and media-copy acknowledgements.",
            file=sys.stderr,
        )
        return 2
    if args.batch_size < 1 or args.batch_size > 10000:
        print("batch-size must be between 1 and 10000.", file=sys.stderr)
        return 2
    if not os.environ.get("BEN_IMPORT_TARGET_URL"):
        print("Set BEN_IMPORT_TARGET_URL to a dedicated staging database; BEN_DATABASE_URL is ignored.", file=sys.stderr)
        return 2

    try:
        report = asyncio.run(_run_import(args))
    except (ImportSafetyError, OSError, sqlite3.Error, SQLAlchemyError, ValueError, json.JSONDecodeError) as error:
        print(
            "BENApp import did not report a confirmed successful completion. "
            "Inspect the staging database and legacy_import_runs audit marker before retrying.",
            file=sys.stderr,
        )
        print(f"Details: {error}", file=sys.stderr)
        return 1

    try:
        _write_report(args.output, report)
    except (OSError, TypeError, ValueError) as error:
        fingerprint = report.get("source_inventory_sha256", "unavailable")
        print(
            "The PostgreSQL import transaction committed successfully, but the result report could not be written. "
            "Do not retry the import. Verify legacy_import_runs using inventory SHA-256 "
            f"{fingerprint} and write a new report path. Details: {error}",
            file=sys.stderr,
        )
        return 3
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
