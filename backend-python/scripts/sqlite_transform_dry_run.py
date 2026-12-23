#!/usr/bin/env python3
"""Read-only, streaming transformation dry-run for BENApp SQLite migration.

This command applies the pure row transformers to every source row in an
approved offline snapshot. It records counts and sanitized issue codes only;
it never exports row values, writes to SQLite, copies media, or connects to
PostgreSQL. No target records are inserted.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sqlite3
import sys
from datetime import UTC, datetime
from pathlib import Path
from typing import Any, Mapping

try:
    from app.models import Base
    from scripts.sqlite_inventory import build_inventory
    from scripts.sqlite_row_transform import (
        RowTransformError,
        _media_context,
        transform_avatar_media_asset_row,
        transform_source_row,
    )
except ModuleNotFoundError:
    from app.models import Base
    from sqlite_inventory import build_inventory
    from sqlite_row_transform import (
        RowTransformError,
        _media_context,
        transform_avatar_media_asset_row,
        transform_source_row,
    )

FORMAT = "benapp-sqlite-transform-dry-run/v1"
INVENTORY_FORMAT = "benapp-sqlite-inventory/v1"
STRUCTURAL_FORMAT = "benapp-sqlite-import-preflight/v1"
COLUMN_AUDIT_FORMAT = "benapp-sqlite-column-audit/v1"
VALUE_FORMAT = "benapp-sqlite-value-preflight/v1"
MEDIA_FORMAT = "benapp-sqlite-media-preflight/v1"
CONTRACT_PATH = Path(__file__).resolve().parents[1] / "sqlite_postgres_import_contract.json"


def _quote_identifier(value: str) -> str:
    return '"' + value.replace('"', '""') + '"'


def _parse_aware_datetime(value: Any, *, field: str) -> datetime:
    if isinstance(value, datetime):
        parsed = value
    elif isinstance(value, str) and value.strip():
        try:
            parsed = datetime.fromisoformat(value.strip().replace("Z", "+00:00"))
        except ValueError as error:
            raise RowTransformError(f"{field} is not a valid ISO timestamp.") from error
    else:
        raise RowTransformError(f"{field} is not a valid ISO timestamp.")
    if parsed.tzinfo is None or parsed.utcoffset() is None:
        raise RowTransformError(f"{field} has no timezone.")
    return parsed.astimezone(UTC)


def _parse_as_of(value: str | datetime) -> datetime:
    parsed = _parse_aware_datetime(value, field="as_of")
    return parsed


def _load_json(path: str | Path) -> dict[str, Any]:
    value = json.loads(Path(path).expanduser().read_text(encoding="utf-8"))
    if not isinstance(value, dict):
        raise ValueError(f"Evidence file must contain a JSON object: {Path(path).name}")
    return value


def _validate_evidence(
    inventory: dict[str, Any],
    structural: dict[str, Any],
    column_audit: dict[str, Any],
    value_report: dict[str, Any],
    media_report: dict[str, Any],
) -> list[str]:
    errors: list[str] = []
    if inventory.get("format") != INVENTORY_FORMAT:
        errors.append("Unsupported SQLite inventory format.")
    if structural.get("format") != STRUCTURAL_FORMAT or structural.get("structural_preflight_passed") is not True:
        errors.append("Structural import preflight is missing or did not pass.")
    if column_audit.get("format") != COLUMN_AUDIT_FORMAT or column_audit.get("structural_column_audit_passed") is not True:
        errors.append("PHP-to-ORM column audit is missing or did not pass.")
    if value_report.get("format") != VALUE_FORMAT or value_report.get("preflight_passed") is not True:
        errors.append("SQLite value preflight is missing or did not pass.")
    if value_report.get("source_inventory_verified") is not True:
        errors.append("Value preflight does not prove that the inventory matches the source snapshot.")
    if value_report.get("source_schema_sha256") != inventory.get("schema_sha256"):
        errors.append("Value preflight schema fingerprint differs from the supplied inventory.")
    media_fingerprint = hashlib.sha256(
        json.dumps(
            media_report,
            ensure_ascii=False,
            sort_keys=True,
            separators=(",", ":"),
        ).encode("utf-8")
    ).hexdigest()
    if value_report.get("media_report_sha256") != media_fingerprint:
        errors.append("Media preflight evidence changed after value validation.")
    if media_report.get("format") != MEDIA_FORMAT or media_report.get("preflight_passed") is not True:
        errors.append("Physical media preflight is missing or did not pass.")
    if inventory.get("summary", {}).get("integrity_ok") is not True:
        errors.append("Inventory does not prove SQLite integrity.")
    if inventory.get("summary", {}).get("foreign_keys_ok") is not True:
        errors.append("Inventory does not prove source foreign-key integrity.")
    if structural.get("source_schema_sha256") != inventory.get("schema_sha256"):
        errors.append("Structural preflight and inventory schema fingerprints differ.")
    if structural.get("source_total_rows") != inventory.get("summary", {}).get("total_rows"):
        errors.append("Structural preflight and inventory row totals differ.")
    return errors


def _target_dependency_order(source_mappings: list[dict[str, Any]]) -> tuple[list[str], list[str]]:
    source_by_target = {item["target"]: item["source"] for item in source_mappings}
    targets = set(source_by_target)
    dependencies: dict[str, set[str]] = {}
    for target in targets:
        table = Base.metadata.tables.get(target)
        if table is None:
            dependencies[target] = set()
            continue
        dependencies[target] = {
            foreign_key.column.table.name
            for column in table.columns
            for foreign_key in column.foreign_keys
            if foreign_key.column.table.name in targets
            and foreign_key.column.table.name != target
        }

    remaining = set(targets)
    ordered: list[str] = []
    while remaining:
        ready = sorted(
            target for target in remaining
            if not (dependencies[target] & remaining)
        )
        if not ready:
            return (
                [source_by_target[target] for target in ordered],
                sorted(source_by_target[target] for target in remaining),
            )
        ordered.extend(ready)
        remaining.difference_update(ready)
    return [source_by_target[target] for target in ordered], []


def _conditional_skip_reason(
    source_table: str,
    row: Mapping[str, Any],
    *,
    as_of: datetime,
) -> str | None:
    if source_table in {"account_deletion_codes", "password_recovery_codes"}:
        expiry = _parse_aware_datetime(row.get("expires_at"), field=f"{source_table}.expires_at")
        if expiry <= as_of:
            return "expired_one_time_code_not_migrated"
        return None

    if source_table == "auth_rate_limits":
        reset_at = row.get("reset_at")
        if isinstance(reset_at, bool) or not isinstance(reset_at, int):
            raise RowTransformError("auth_rate_limits.reset_at is not an integer epoch.")
        if reset_at <= int(as_of.timestamp()):
            return "expired_rate_limit_bucket_not_migrated"
        return None

    if source_table == "live_peers":
        return "transient_live_peer_state_not_migrated_without_retention_policy"

    if source_table == "live_signals":
        return "transient_webrtc_signaling_never_replayed"

    return None


def _issue_code(error: RowTransformError) -> str:
    message = str(error).lower()
    if "no timezone" in message:
        return "source_timestamp_timezone_missing"
    if "timestamp" in message or "iso" in message:
        return "source_timestamp_invalid"
    if "checksum" in message or "sha-256" in message:
        return "media_checksum_evidence_invalid"
    if "mime" in message or "signature" in message:
        return "media_type_evidence_invalid"
    if "not approved" in message or "pending" in message or "rejected" in message:
        return "media_not_approved_for_public_reference"
    if "media" in message or "avatar" in message or "filename" in message:
        return "media_reference_or_plan_invalid"
    if "length" in message:
        return "target_text_length_exceeded"
    if "null" in message:
        return "required_target_value_null"
    if "integer" in message:
        return "source_integer_invalid"
    if "boolean" in message:
        return "source_boolean_invalid"
    if "json" in message or "category" in message:
        return "source_json_invalid"
    return "source_row_transform_invalid"


def _validate_required_target_values(
    target_table: str,
    values: Mapping[str, Any],
) -> str | None:
    table = Base.metadata.tables.get(target_table)
    if table is None:
        return "target_orm_table_missing"
    for column in table.columns:
        if column.name in values or column.nullable:
            continue
        if column.primary_key and column.autoincrement is not False:
            continue
        if column.default is not None or column.server_default is not None:
            continue
        return "required_target_column_unmapped"
    return None


def build_transform_dry_run(
    database_path: str | Path,
    *,
    inventory: dict[str, Any],
    structural_report: dict[str, Any],
    column_audit: dict[str, Any],
    value_report: dict[str, Any],
    media_report: dict[str, Any],
    as_of: str | datetime,
    contract: dict[str, Any] | None = None,
    batch_size: int = 500,
) -> dict[str, Any]:
    """Stream every mapped source row through its pure transformer, without writing."""
    if batch_size < 1 or batch_size > 10000:
        raise ValueError("batch_size must be between 1 and 10000.")
    timestamp = _parse_as_of(as_of)
    source = Path(database_path).expanduser().resolve(strict=True)
    if not source.is_file():
        raise ValueError("The SQLite snapshot path must refer to a file.")

    selected_contract = contract or json.loads(CONTRACT_PATH.read_text(encoding="utf-8"))
    errors = _validate_evidence(
        inventory, structural_report, column_audit, value_report, media_report
    )
    mappings = selected_contract.get("mappings")
    if not isinstance(mappings, list) or not mappings:
        raise ValueError("Import contract has no source-to-target mappings.")
    if len({item.get("source") for item in mappings}) != len(mappings):
        errors.append("Import contract contains duplicate source mappings.")
    expected_count = selected_contract.get("source", {}).get("expected_domain_table_count")
    if expected_count != len(mappings):
        errors.append("Import contract source table count does not match its mapping list.")

    mapped_sources = {item.get("source") for item in mappings}
    audited_sources = {
        item.get("source_table") for item in column_audit.get("tables", [])
        if isinstance(item, dict)
    }
    if mapped_sources != audited_sources:
        errors.append("Column audit table set does not match the import contract.")

    order, dependency_cycles = _target_dependency_order(mappings)
    if dependency_cycles:
        errors.append(f"Target foreign-key dependency cycle requires an explicit import strategy: {dependency_cycles}")
    order_position = {source_name: index for index, source_name in enumerate(order)}
    ordered_mappings = sorted(
        mappings,
        key=lambda item: (order_position.get(item["source"], len(order)), item["source"]),
    )

    media_context = _media_context(media_report) if not errors else None

    before = source.stat()
    actual_inventory = build_inventory(source)
    if actual_inventory.get("schema_sha256") != inventory.get("schema_sha256"):
        errors.append("Supplied inventory does not match the SQLite snapshot schema.")
    if actual_inventory.get("tables") != inventory.get("tables"):
        errors.append("Supplied inventory row counts or fingerprints do not match the SQLite snapshot.")
    if actual_inventory.get("summary") != inventory.get("summary"):
        errors.append("Supplied inventory summary does not match the SQLite snapshot.")
    if actual_inventory.get("sqlite") != inventory.get("sqlite"):
        errors.append("Supplied inventory integrity evidence does not match the SQLite snapshot.")
    after_inventory = source.stat()
    if (before.st_size, before.st_mtime_ns) != (after_inventory.st_size, after_inventory.st_mtime_ns):
        errors.append("Offline SQLite snapshot changed while inventory was being verified.")

    connection = sqlite3.connect(f"{source.as_uri()}?mode=ro", uri=True)
    connection.row_factory = sqlite3.Row
    table_reports: list[dict[str, Any]] = []
    target_counts: dict[str, int] = {}
    total_seen = 0
    total_planned = 0
    total_skipped = 0
    total_rejected = 0
    derived_avatar_rows = 0

    try:
        connection.execute("PRAGMA query_only = ON")
        connection.execute("PRAGMA busy_timeout = 5000")
        connection.execute("BEGIN")

        for mapping in ordered_mappings:
            source_table = mapping["source"]
            target_table = mapping["target"]
            strategy = mapping["strategy"]
            stats: dict[str, Any] = {
                "source_table": source_table,
                "target_table": target_table,
                "strategy": strategy,
                "rows_seen": 0,
                "rows_planned": 0,
                "rows_skipped": 0,
                "rows_rejected": 0,
                "skip_reasons": {},
                "issues": {},
            }

            query = f"SELECT * FROM {_quote_identifier(source_table)}"
            try:
                cursor = connection.execute(query)
                while batch := cursor.fetchmany(batch_size):
                    for source_row in batch:
                        row = dict(source_row)
                        stats["rows_seen"] += 1
                        total_seen += 1
                        try:
                            skip_reason = _conditional_skip_reason(
                                source_table, row, as_of=timestamp
                            )
                        except RowTransformError as error:
                            code = _issue_code(error)
                            stats["rows_rejected"] += 1
                            stats["issues"][code] = stats["issues"].get(code, 0) + 1
                            total_rejected += 1
                            continue

                        if skip_reason is not None:
                            stats["rows_skipped"] += 1
                            stats["skip_reasons"][skip_reason] = (
                                stats["skip_reasons"].get(skip_reason, 0) + 1
                            )
                            total_skipped += 1
                            continue

                        try:
                            transformed_target, transformed = transform_source_row(
                                source_table,
                                row,
                                contract=selected_contract,
                                media_report=media_report,
                                media_context=media_context,
                            )
                            if transformed_target != target_table:
                                raise RowTransformError("Transformed target table differs from contract.")
                            missing = _validate_required_target_values(
                                target_table, transformed
                            )
                            if missing is not None:
                                raise RowTransformError(missing)

                            avatar_row = None
                            if source_table == "users":
                                avatar_row = transform_avatar_media_asset_row(
                                    row, media_report=media_report, media_context=media_context
                                )
                                if avatar_row is not None:
                                    missing_avatar = _validate_required_target_values(
                                        "media_assets", avatar_row
                                    )
                                    if missing_avatar is not None:
                                        raise RowTransformError(missing_avatar)

                            stats["rows_planned"] += 1
                            target_counts[target_table] = target_counts.get(target_table, 0) + 1
                            total_planned += 1
                            if avatar_row is not None:
                                derived_avatar_rows += 1
                                target_counts["media_assets"] = (
                                    target_counts.get("media_assets", 0) + 1
                                )
                        except RowTransformError as error:
                            code = _issue_code(error)
                            stats["rows_rejected"] += 1
                            stats["issues"][code] = stats["issues"].get(code, 0) + 1
                            total_rejected += 1
                        except (TypeError, ValueError, KeyError):
                            stats["rows_rejected"] += 1
                            stats["issues"]["unexpected_source_row_transform_error"] = (
                                stats["issues"].get("unexpected_source_row_transform_error", 0) + 1
                            )
                            total_rejected += 1
            except sqlite3.Error:
                stats["issues"]["source_table_scan_failed"] = 1
                errors.append(f"Could not stream source table: {source_table}")
            table_reports.append(stats)
    finally:
        connection.close()

    final_stat = source.stat()
    if (before.st_size, before.st_mtime_ns) != (final_stat.st_size, final_stat.st_mtime_ns):
        errors.append("Offline SQLite snapshot changed while transformation dry-run was running.")

    passed = not errors and total_rejected == 0
    return {
        "format": FORMAT,
        "as_of": timestamp.isoformat(),
        "batch_size": batch_size,
        "database_open_mode": "read_only_query_only_transaction",
        "source_inventory_verified": actual_inventory.get("schema_sha256") == inventory.get("schema_sha256")
        and actual_inventory.get("tables") == inventory.get("tables"),
        "dependency_order": order,
        "dependency_cycles": dependency_cycles,
        "source_rows_seen": total_seen,
        "target_rows_planned": total_planned,
        "rows_skipped_by_policy": total_skipped,
        "rows_rejected": total_rejected,
        "derived_avatar_media_rows": derived_avatar_rows,
        "target_row_counts": dict(sorted(target_counts.items())),
        "tables": table_reports,
        "errors": errors,
        "issues_present": total_rejected > 0 or bool(errors),
        "dry_run_passed": passed,
        "database_modified": False,
        "media_copied_or_renamed": False,
        "postgresql_connected": False,
        "records_imported": False,
        "row_values_exported": False,
        "rehearsal_ready": False,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Stream source rows through BENApp migration transforms without writing or exporting records."
    )
    parser.add_argument("database", help="Offline, transactionally consistent SQLite snapshot.")
    parser.add_argument("--acknowledge-offline-backup", action="store_true")
    parser.add_argument("--inventory", required=True)
    parser.add_argument("--structural-report", required=True)
    parser.add_argument("--column-audit", required=True)
    parser.add_argument("--value-report", required=True)
    parser.add_argument("--media-report", required=True)
    parser.add_argument("--as-of", required=True, help="Explicit timezone-aware ISO-8601 cutoff.")
    parser.add_argument("--batch-size", type=int, default=500)
    parser.add_argument("--output")
    args = parser.parse_args(argv)

    if not args.acknowledge_offline_backup:
        print("Refusing to inspect a database not explicitly identified as an offline backup.", file=sys.stderr)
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
        print("Report output must not overwrite the database or an evidence input.", file=sys.stderr)
        return 2

    try:
        report = build_transform_dry_run(
            source,
            inventory=_load_json(evidence_paths[0]),
            structural_report=_load_json(evidence_paths[1]),
            column_audit=_load_json(evidence_paths[2]),
            value_report=_load_json(evidence_paths[3]),
            media_report=_load_json(evidence_paths[4]),
            as_of=args.as_of,
            batch_size=args.batch_size,
        )
    except (OSError, sqlite3.Error, json.JSONDecodeError, ValueError) as error:
        print(f"SQLite transform dry-run failed: {error}", file=sys.stderr)
        return 2

    rendered = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if target is None:
        sys.stdout.write(rendered)
    else:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(rendered, encoding="utf-8")
    return 0 if report["dry_run_passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
