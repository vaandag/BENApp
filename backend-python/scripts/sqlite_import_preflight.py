#!/usr/bin/env python3
"""Structural preflight for the BENApp SQLite → PostgreSQL import contract.

This command reads an inventory JSON created by sqlite_inventory.py and checks
that every expected PHP table has an explicit target mapping, every target is
present in the Python ORM, and the source inventory is structurally healthy.
It never opens either database and never imports or exports row data.
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path
from typing import Any

from app.models import Base

INVENTORY_FORMAT = "benapp-sqlite-inventory/v1"
CONTRACT_PATH = Path(__file__).resolve().parents[1] / "sqlite_postgres_import_contract.json"
SHA256_RE = re.compile(r"^[a-f0-9]{64}$")


def load_contract() -> dict[str, Any]:
    """Load the version-controlled import contract."""
    return json.loads(CONTRACT_PATH.read_text(encoding="utf-8"))


def build_preflight_report(
    inventory: dict[str, Any],
    *,
    contract: dict[str, Any] | None = None,
    target_tables: set[str] | None = None,
) -> dict[str, Any]:
    """Build a metadata-only report; no database connection is opened."""
    selected_contract = contract if contract is not None else load_contract()
    available_targets = (
        set(Base.metadata.tables) if target_tables is None else set(target_tables)
    )
    errors: list[str] = []

    if inventory.get("format") != INVENTORY_FORMAT:
        errors.append("Unsupported or missing SQLite inventory format.")

    mappings = selected_contract.get("mappings")
    if not isinstance(mappings, list) or not mappings:
        raise ValueError("Import contract has no source-to-target mappings.")

    source_to_target: dict[str, str] = {}
    for item in mappings:
        if not isinstance(item, dict):
            raise ValueError("Import contract mapping entries must be objects.")
        source = item.get("source")
        target = item.get("target")
        strategy = item.get("strategy")
        if not all(isinstance(value, str) and value for value in (source, target, strategy)):
            raise ValueError("Import contract mapping has a blank source, target or strategy.")
        if source in source_to_target:
            errors.append(f"Duplicate source mapping: {source}")
        source_to_target[source] = target

    system_tables = selected_contract.get("source", {}).get("system_tables", {})
    if not isinstance(system_tables, dict):
        raise ValueError("Import contract source.system_tables must be an object.")
    expected_sources = set(source_to_target)
    expected_system = set(system_tables)
    expected_all = expected_sources | expected_system

    raw_tables = inventory.get("tables")
    if not isinstance(raw_tables, list):
        raise ValueError("SQLite inventory tables must be an array.")

    table_by_name: dict[str, dict[str, Any]] = {}
    for item in raw_tables:
        if not isinstance(item, dict) or not isinstance(item.get("name"), str):
            errors.append("SQLite inventory contains a table without a valid name.")
            continue
        name = item["name"]
        if name in table_by_name:
            errors.append(f"Duplicate table entry in SQLite inventory: {name}")
        table_by_name[name] = item

    observed = set(table_by_name)
    missing_sources = sorted(expected_sources - observed)
    missing_system = sorted(expected_system - observed)
    unknown_sources = sorted(observed - expected_all)

    if missing_sources:
        errors.append(f"Expected PHP domain tables are missing: {missing_sources}")
    if missing_system:
        errors.append(f"Expected SQLite migration manifest tables are missing: {missing_system}")
    if unknown_sources:
        errors.append(f"Unmapped SQLite source tables were found: {unknown_sources}")

    declared_source_count = selected_contract.get("source", {}).get(
        "expected_domain_table_count"
    )
    if declared_source_count != len(expected_sources):
        errors.append(
            "Import contract expected_domain_table_count does not match its mappings."
        )

    target_only_entries = selected_contract.get("target", {}).get(
        "target_only_tables", []
    )
    if not isinstance(target_only_entries, list):
        raise ValueError("Import contract target.target_only_tables must be an array.")
    target_only: set[str] = set()
    for item in target_only_entries:
        if not isinstance(item, dict) or not isinstance(item.get("table"), str):
            raise ValueError("Target-only import contract entries require a table name.")
        target_only.add(item["table"])

    mapped_targets = set(source_to_target.values())
    overlap = sorted(mapped_targets & target_only)
    if overlap:
        errors.append(f"Target-only tables must not also have source mappings: {overlap}")
    targets = sorted(mapped_targets | target_only)
    missing_targets = sorted(set(targets) - available_targets)
    if missing_targets:
        errors.append(f"Python ORM target tables are missing: {missing_targets}")

    inventory_summary = inventory.get("summary", {})
    declared_table_count = inventory_summary.get("table_count")
    if declared_table_count != len(table_by_name):
        errors.append("SQLite inventory table_count does not match its table entries.")
    observed_row_counts = [
        item.get("row_count")
        for item in table_by_name.values()
        if isinstance(item.get("row_count"), int) and item.get("row_count") >= 0
    ]
    declared_total_rows = inventory_summary.get("total_rows")
    if declared_total_rows != sum(observed_row_counts):
        errors.append("SQLite inventory total_rows does not match its table row counts.")
    schema_checksum = inventory.get("schema_sha256")
    if not isinstance(schema_checksum, str) or not SHA256_RE.fullmatch(schema_checksum):
        errors.append("SQLite inventory schema_sha256 is invalid.")

    for name, table in table_by_name.items():
        row_count = table.get("row_count")
        checksum = table.get("rows_sha256")
        if not isinstance(row_count, int) or row_count < 0:
            errors.append(f"Invalid row_count in inventory for {name}.")
        if not isinstance(checksum, str) or not SHA256_RE.fullmatch(checksum):
            errors.append(f"Invalid rows_sha256 in inventory for {name}.")

    integrity_ok = (
        inventory.get("summary", {}).get("integrity_ok") is True
        and inventory.get("sqlite", {}).get("quick_check") == ["ok"]
    )
    foreign_keys_ok = (
        inventory.get("summary", {}).get("foreign_keys_ok") is True
        and inventory.get("sqlite", {}).get("foreign_key_violation_count") == 0
    )
    if not integrity_ok:
        errors.append("SQLite quick_check did not pass.")
    if not foreign_keys_ok:
        errors.append("SQLite foreign_key_check did not pass.")

    table_audits: list[dict[str, Any]] = []
    for source, target in sorted(source_to_target.items()):
        table = table_by_name.get(source)
        if table is None:
            continue
        row_count = table.get("row_count")
        checksum = table.get("rows_sha256")
        table_audits.append(
            {
                "source": source,
                "target": target,
                "row_count": row_count if isinstance(row_count, int) else None,
                "rows_sha256": checksum if isinstance(checksum, str) else None,
            }
        )

    return {
        "format": "benapp-sqlite-import-preflight/v1",
        "contract_format": selected_contract.get("format"),
        "structural_preflight_passed": not errors,
        "import_performed": False,
        "rehearsal_ready": False,
        "source_domain_tables_expected": len(expected_sources),
        "source_domain_tables_observed": len(expected_sources & observed),
        "source_system_tables_expected": len(expected_system),
        "source_system_tables_observed": len(expected_system & observed),
        "target_tables_required": len(targets),
        "target_tables_verified": len(set(targets) & available_targets),
        "target_only_tables_required": len(target_only),
        "target_only_tables_verified": len(target_only & available_targets),
        "source_total_rows": inventory.get("summary", {}).get("total_rows"),
        "source_schema_sha256": inventory.get("schema_sha256"),
        "missing_source_tables": missing_sources,
        "missing_system_tables": missing_system,
        "unknown_source_tables": unknown_sources,
        "missing_target_tables": missing_targets,
        "integrity_ok": integrity_ok,
        "foreign_keys_ok": foreign_keys_ok,
        "table_audits": table_audits,
        "unproven_rehearsal_gates": selected_contract.get(
            "rehearsal_gates_not_proven_by_this_contract", []
        ),
        "errors": errors,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Validate a BENApp SQLite inventory against the versioned "
            "PHP-to-Python import contract without importing data."
        )
    )
    parser.add_argument("inventory", help="JSON report from sqlite_inventory.py.")
    parser.add_argument("--output", help="Optional JSON report destination.")
    args = parser.parse_args(argv)

    source = Path(args.inventory).expanduser().resolve()
    target = Path(args.output).expanduser() if args.output else None
    if target is not None and target.resolve() == source:
        print("Preflight output must not overwrite the inventory input.", file=sys.stderr)
        return 2

    try:
        inventory = json.loads(source.read_text(encoding="utf-8"))
        report = build_preflight_report(inventory)
    except (OSError, json.JSONDecodeError, ValueError) as error:
        print(f"SQLite import preflight failed: {error}", file=sys.stderr)
        return 2

    rendered = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if target is not None:
        target.resolve().parent.mkdir(parents=True, exist_ok=True)
        target.resolve().write_text(rendered, encoding="utf-8")
    else:
        sys.stdout.write(rendered)

    return 0 if report["structural_preflight_passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
