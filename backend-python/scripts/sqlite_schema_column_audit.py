#!/usr/bin/env python3
"""Audit PHP/SQLite source columns against Python/PostgreSQL ORM columns.

The tool evaluates only literal CREATE TABLE / ALTER TABLE statements in the
versioned PHP migration files inside an in-memory SQLite database. It does not
read the live SQLite database, connect to PostgreSQL, or move any user data.
"""

from __future__ import annotations

import argparse
import json
import re
import sqlite3
import sys
from pathlib import Path
from typing import Any

from sqlalchemy import Boolean, DateTime, Float, Integer, JSON, String, Text
from sqlalchemy.sql.sqltypes import BigInteger, Numeric

from app.models import Base

REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
BACKEND_ROOT = REPOSITORY_ROOT / "backend-python"
CONTRACT_PATH = BACKEND_ROOT / "sqlite_postgres_import_contract.json"
PHP_MIGRATION_FILES = (
    "backend/modules/identity/migrations.php",
    "backend/modules/memories/migrations.php",
    "backend/modules/social/migrations.php",
    "backend/modules/connect/migrations.php",
    "backend/modules/trust/migrations.php",
    "backend/modules/economy/migrations.php",
    "backend/modules/world/migrations.php",
)
VERSION_BLOCK_RE = re.compile(
    r"""(?P<quote>['"])(?P<version>\d{3}_[A-Za-z0-9_]+)(?P=quote)\s*=>\s*\[(?P<body>.*?)\n\s*\],""",
    re.DOTALL,
)
SQL_ENTRY_RE = re.compile(
    r"""(?m)^\s*(?P<position>\d+)\s*=>\s*(?P<literal>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')\s*,?\s*$""",
    re.DOTALL,
)


def _decode_php_literal(literal: str) -> str:
    quote = literal[0]
    body = literal[1:-1]
    if quote == "'":
        return re.sub(r"\\([\\'])", r"\1", body)
    return body.replace(r'\"', '"').replace(r"\\", "\\")


def _migration_statements() -> list[tuple[str, int, str, str]]:
    statements: list[tuple[str, int, str, str]] = []
    for relative_path in PHP_MIGRATION_FILES:
        source = (REPOSITORY_ROOT / relative_path).read_text(encoding="utf-8")
        for block in VERSION_BLOCK_RE.finditer(source):
            version = block.group("version")
            for entry in SQL_ENTRY_RE.finditer(block.group("body")):
                sql = _decode_php_literal(entry.group("literal")).strip()
                if sql.upper().startswith(("CREATE TABLE", "ALTER TABLE")):
                    statements.append(
                        (version, int(entry.group("position")), relative_path, sql)
                    )
    return sorted(statements, key=lambda row: (row[0], row[1], row[2]))


def _build_php_schema() -> tuple[sqlite3.Connection, list[dict[str, str]]]:
    connection = sqlite3.connect(":memory:")
    connection.row_factory = sqlite3.Row
    executed: list[dict[str, str]] = []
    for version, position, source_file, sql in _migration_statements():
        try:
            connection.execute(sql)
            executed.append(
                {
                    "version": version,
                    "position": str(position),
                    "source_file": source_file,
                    "operation": sql.split(None, 2)[0].upper(),
                }
            )
        except sqlite3.OperationalError as error:
            # The PHP migration runner supports older DBs where a column can
            # already exist from a historical baseline. Reproduce that
            # idempotent outcome while rejecting every other DDL failure.
            if sql.upper().startswith("ALTER TABLE") and "duplicate column name" in str(error).lower():
                executed.append(
                    {
                        "version": version,
                        "position": str(position),
                        "source_file": source_file,
                        "operation": "ALTER_TABLE_DUPLICATE_COLUMN_SKIPPED",
                    }
                )
                continue
            connection.close()
            raise RuntimeError(
                f"Could not apply PHP migration {version} ({source_file}): {error}; SQL={sql}"
            ) from error
    return connection, executed


def _sqlite_affinity(declared_type: str) -> str:
    value = declared_type.upper()
    if "INT" in value:
        return "integer"
    if any(token in value for token in ("CHAR", "CLOB", "TEXT")):
        return "text"
    if "BLOB" in value or not value.strip():
        return "blob"
    if any(token in value for token in ("REAL", "FLOA", "DOUB")):
        return "real"
    return "numeric"


def _target_kind(column_type: Any) -> str:
    if isinstance(column_type, Boolean):
        return "boolean"
    if isinstance(column_type, DateTime):
        return "datetime"
    if isinstance(column_type, (BigInteger, Integer)):
        return "integer"
    if isinstance(column_type, Float):
        return "real"
    if isinstance(column_type, Numeric):
        return "numeric"
    if isinstance(column_type, JSON):
        return "json"
    if isinstance(column_type, (String, Text)):
        return "text"
    return type(column_type).__name__.lower()


def _column_value_checks(source_affinity: str, target_column: Any) -> list[str]:
    checks: list[str] = []
    target_kind = _target_kind(target_column.type)
    if source_affinity == "integer" and target_kind == "integer":
        if isinstance(target_column.type, BigInteger):
            checks.append("scan_signed_int64_range")
        else:
            checks.append("scan_postgresql_int32_range")
    if source_affinity == "text" and target_kind == "text":
        max_length = getattr(target_column.type, "length", None)
        if max_length:
            checks.append(f"scan_max_string_length_{max_length}")
    if source_affinity == "text" and target_kind == "datetime":
        checks.append("parse_every_timestamp_and_reject_ambiguous_timezone")
    if source_affinity == "integer" and target_kind == "boolean":
        checks.append("verify_every_value_is_zero_or_one")
    if source_affinity == "text" and target_kind == "json":
        checks.append("parse_every_json_value_and_validate_expected_shape")
    return checks


def _conversion_for(source_affinity: str, target_kind: str) -> str:
    if source_affinity == target_kind:
        return "direct"
    if source_affinity == "text" and target_kind == "datetime":
        return "parse_timestamp_normalize_utc"
    if source_affinity == "integer" and target_kind == "boolean":
        return "integer_0_1_to_boolean_validate_domain"
    if source_affinity == "text" and target_kind == "json":
        return "parse_json_text_validate_shape"
    if source_affinity in {"integer", "real", "numeric"} and target_kind in {
        "integer", "real", "numeric"
    }:
        return "numeric_cast_validate_precision_and_range"
    if target_kind == "text":
        return "stringify_without_loss"
    return f"explicit_conversion_required:{source_affinity}_to_{target_kind}"


def _target_column_policy(
    table_name: str,
    column_name: str,
    column: Any,
    policies: dict[str, dict[str, str]],
) -> str:
    configured = policies.get(table_name, {}).get(column_name)
    if configured:
        return configured
    if column.primary_key and column.autoincrement is not False:
        return "database_generated_target_identifier"
    if column.nullable:
        return "set_null"
    if column.server_default is not None or column.default is not None:
        return "apply_target_default"
    return "UNMAPPED_REQUIRED_TARGET_COLUMN"


def build_column_audit(
    *,
    contract: dict[str, Any] | None = None,
    php_schema: sqlite3.Connection | None = None,
) -> dict[str, Any]:
    selected_contract = contract or json.loads(CONTRACT_PATH.read_text(encoding="utf-8"))
    owns_connection = php_schema is None
    source, executed = _build_php_schema() if php_schema is None else (php_schema, [])
    errors: list[str] = []
    table_reports: list[dict[str, Any]] = []

    renames = selected_contract.get("column_renames", {})
    target_only_policies = selected_contract.get("target_only_column_policies", {})
    mappings = selected_contract.get("mappings", [])

    try:
        observed_source_tables = {
            str(row["name"])
            for row in source.execute(
                "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'"
            )
        }
        mapping_sources = {item["source"] for item in mappings}
        if observed_source_tables != mapping_sources:
            errors.append(
                "PHP migration DDL table set differs from the import contract: "
                f"missing={sorted(mapping_sources - observed_source_tables)}, "
                f"unmapped={sorted(observed_source_tables - mapping_sources)}"
            )

        for item in mappings:
            source_name = item["source"]
            target_name = item["target"]
            if target_name not in Base.metadata.tables:
                errors.append(f"Python ORM table is missing: {target_name}")
                continue
            if source_name not in observed_source_tables:
                continue

            target_table = Base.metadata.tables[target_name]
            table_renames = renames.get(source_name, {})
            source_columns = source.execute(
                f'PRAGMA table_info("{source_name.replace(chr(34), chr(34) * 2)}")'
            ).fetchall()

            mapped_pairs: list[dict[str, Any]] = []
            mapped_target_names: set[str] = set()
            source_only: list[str] = []
            for source_column in source_columns:
                source_column_name = str(source_column["name"])
                target_column_name = table_renames.get(source_column_name, source_column_name)
                target_column = target_table.columns.get(target_column_name)
                source_type = str(source_column["type"] or "")
                if target_column is None:
                    source_only.append(source_column_name)
                    errors.append(
                        f"{source_name}.{source_column_name} has no target column "
                        f"({target_name}.{target_column_name})."
                    )
                    continue

                mapped_target_names.add(target_column_name)
                source_affinity = _sqlite_affinity(source_type)
                target_kind = _target_kind(target_column.type)
                conversion = _conversion_for(source_affinity, target_kind)
                value_checks = _column_value_checks(source_affinity, target_column)
                source_primary_key_order = int(source_column["pk"])
                source_required = bool(source_column["notnull"]) or source_primary_key_order > 0
                source_nullable = not source_required
                configured_value_transform = selected_contract.get(
                    "column_value_transforms", {}
                ).get(source_name, {}).get(source_column_name, "none")
                if conversion.startswith("explicit_conversion_required"):
                    errors.append(
                        f"{source_name}.{source_column_name} requires an explicit "
                        f"conversion to {target_name}.{target_column_name}."
                    )
                nulls_normalized = configured_value_transform == (
                    "replace_legacy_null_with_empty_string_to_match_python_non_null_default"
                )
                if source_nullable and not target_column.nullable and not nulls_normalized:
                    errors.append(
                        f"{source_name}.{source_column_name} permits NULL but "
                        f"{target_name}.{target_column_name} does not."
                    )
                mapped_pairs.append(
                    {
                        "source": source_column_name,
                        "target": target_column_name,
                        "source_declared_type": source_type,
                        "source_affinity": source_affinity,
                        "source_not_null": source_required,
                        "source_nullable": source_nullable,
                        "source_primary_key_order": source_primary_key_order,
                        "target_type": str(target_column.type),
                        "target_kind": target_kind,
                        "target_max_length": getattr(target_column.type, "length", None),
                        "target_nullable": bool(target_column.nullable),
                        "conversion": conversion,
                        "value_transform": configured_value_transform,
                        "value_checks": value_checks,
                        "requires_source_value_scan": bool(value_checks)
                        or configured_value_transform != "none",
                    }
                )

            target_only: list[dict[str, str]] = []
            for target_column in target_table.columns:
                if target_column.name in mapped_target_names:
                    continue
                policy = _target_column_policy(
                    target_name,
                    target_column.name,
                    target_column,
                    target_only_policies,
                )
                target_only.append({"column": target_column.name, "policy": policy})
                if policy == "UNMAPPED_REQUIRED_TARGET_COLUMN":
                    errors.append(
                        f"{target_name}.{target_column.name} is required but has no "
                        "source column or explicit target-only policy."
                    )

            table_reports.append(
                {
                    "source_table": source_name,
                    "target_table": target_name,
                    "source_column_count": len(source_columns),
                    "target_column_count": len(target_table.columns),
                    "mapped_columns": mapped_pairs,
                    "source_only_columns": source_only,
                    "target_only_columns": target_only,
                }
            )

        all_mapped_columns = [
            column
            for table in table_reports
            for column in table["mapped_columns"]
        ]
        all_target_only_columns = [
            column
            for table in table_reports
            for column in table["target_only_columns"]
        ]
        return {
            "format": "benapp-sqlite-column-audit/v1",
            "contract_format": selected_contract.get("format"),
            "schema_source": "literal_php_migration_ddl_in_memory_sqlite",
            "live_database_opened": False,
            "postgresql_connection_opened": False,
            "data_rows_read": False,
            "migration_ddl_operations_applied": len(executed),
            "table_count": len(table_reports),
            "source_table_count": len(observed_source_tables),
            "mapped_column_count": len(all_mapped_columns),
            "columns_requiring_source_value_scan": sum(
                1 for column in all_mapped_columns
                if column["requires_source_value_scan"]
            ),
            "columns_with_explicit_value_transforms": sum(
                1 for column in all_mapped_columns
                if column["value_transform"] != "none"
            ),
            "target_only_column_count": len(all_target_only_columns),
            "structural_column_audit_passed": not errors,
            "import_performed": False,
            "rehearsal_ready": False,
            "tables": table_reports,
            "errors": errors,
        }
    finally:
        if owns_connection:
            source.close()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Compare literal PHP SQLite migration columns with Python ORM columns; "
            "does not connect to production databases or move records."
        )
    )
    parser.add_argument("--output", help="Optional JSON report destination.")
    args = parser.parse_args(argv)
    target = Path(args.output).expanduser() if args.output else None
    try:
        report = build_column_audit()
    except (OSError, sqlite3.Error, RuntimeError, ValueError) as error:
        print(f"SQLite column audit failed: {error}", file=sys.stderr)
        return 2

    rendered = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if target is None:
        sys.stdout.write(rendered)
    else:
        target = target.resolve()
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(rendered, encoding="utf-8")
    return 0 if report["structural_column_audit_passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
