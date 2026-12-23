#!/usr/bin/env python3
"""Read-only value-level validation for BENApp SQLite to PostgreSQL migration.

This is a report-only planner. It verifies that inventory, schema and media
evidence belongs to the supplied offline SQLite snapshot, scans every column
marked for value checks by sqlite_schema_column_audit.py, and validates the
explicit transformations in sqlite_postgres_import_contract.json. It never
exports row values, modifies SQLite/files, connects to PostgreSQL or imports.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import math
import re
import sqlite3
import sys
from datetime import datetime
from pathlib import Path
from typing import Any
from urllib.parse import unquote, urlsplit

try:
    from scripts.sqlite_inventory import build_inventory
except ModuleNotFoundError:
    from sqlite_inventory import build_inventory  # Script-mode import from this directory.

FORMAT = "benapp-sqlite-value-preflight/v1"
INVENTORY_FORMAT = "benapp-sqlite-inventory/v1"
STRUCTURAL_FORMAT = "benapp-sqlite-import-preflight/v1"
COLUMN_AUDIT_FORMAT = "benapp-sqlite-column-audit/v1"
MEDIA_FORMAT = "benapp-sqlite-media-preflight/v1"
CONTRACT_PATH = Path(__file__).resolve().parents[1] / "sqlite_postgres_import_contract.json"
SHA256_RE = re.compile(r"^[a-f0-9]{64}$")
AVATAR_OWNER_RE = re.compile(r"^u_(\d+)_")
SUPPORTED_EXTENSIONS = {
    "jpg", "png", "webp", "mp4", "mov", "webm",
    "mp3", "m4a", "aac", "wav", "ogg", "flac",
}
EXPECTED_TRANSFORMS = {
    ("sessions", "token"): "preserve_valid_sha256_digest_or_sha256_hash_exact_legacy_bearer_bytes",
    ("memories", "media_url"): "map_php_source_filename_to_deterministic_python_stored_name_and_rewrite_protected_api_media_route",
    ("lives", "place"): "replace_legacy_null_with_empty_string_to_match_python_non_null_default",
    ("users", "avatar_url"): "verify_copy_avatar_file_create_approved_media_asset_and_rewrite_url_to_private_python_media_route",
    ("media_moderation_assets", "filename"): "derive_32_hex_sha256_prefix_stored_name_from_legacy_filename_and_rename_verified_physical_file",
    ("media_moderation_assets", "status"): "map_review_to_pending_and_preserve_approved_rejected",
    ("media_moderation_assets", "categories"): "parse_json_string_array_and_convert_names_to_boolean_category_map",
}


def _quote(value: str) -> str:
    return '"' + value.replace('"', '""') + '"'


def _load_json(path: str | Path) -> dict[str, Any]:
    value = json.loads(Path(path).expanduser().read_text(encoding="utf-8"))
    if not isinstance(value, dict):
        raise ValueError(f"Evidence file must contain a JSON object: {Path(path).name}")
    return value


def _url_filename(value: Any) -> str | None:
    if value is None or value == "":
        return None
    if not isinstance(value, str):
        raise ValueError("A non-empty media URL is not text.")
    path = unquote(urlsplit(value).path)
    filename = path.rsplit("/", 1)[-1] if path else ""
    if not filename or filename in {".", ".."} or "\\" in filename or "/" in filename:
        raise ValueError("A media URL does not contain a safe filename.")
    return filename


def _stored_name(filename: str) -> str:
    suffix = Path(filename).suffix.removeprefix(".").lower()
    if suffix not in SUPPORTED_EXTENSIONS:
        raise ValueError("Media extension is not supported by the Python API.")
    digest = hashlib.sha256(filename.encode("utf-8")).hexdigest()[:32]
    return f"{digest}.{suffix}"


def _timestamp(value: Any) -> tuple[bool, str]:
    if not isinstance(value, str) or not value.strip():
        return False, "invalid_timestamp"
    try:
        parsed = datetime.fromisoformat(value.strip().replace("Z", "+00:00"))
    except ValueError:
        return False, "invalid_timestamp"
    if parsed.tzinfo is None or parsed.utcoffset() is None:
        return False, "timestamp_timezone_missing"
    return True, ""


def _record_issue(issues: dict[str, int], code: str, count: int = 1) -> None:
    if count:
        issues[code] = issues.get(code, 0) + count


def _check_column_value(
    column: dict[str, Any],
    value: Any,
    issues: dict[str, int],
) -> None:
    if column.get("value_transform") == EXPECTED_TRANSFORMS[("sessions", "token")]:
        if not isinstance(value, str) or not value:
            _record_issue(issues, "invalid_legacy_session_token")
        elif not SHA256_RE.fullmatch(value):
            try:
                value.encode("utf-8", errors="strict")
            except UnicodeEncodeError:
                _record_issue(issues, "session_token_not_utf8")
    if value is None:
        if not column.get("target_nullable", True) and column.get("value_transform") == "none":
            _record_issue(issues, "required_target_value_null")
        return

    for check in column.get("value_checks", []):
        if check == "scan_signed_int64_range":
            if isinstance(value, bool) or not isinstance(value, int) or not -(2**63) <= value < 2**63:
                _record_issue(issues, "signed_int64_out_of_range")
        elif check == "scan_postgresql_int32_range":
            if isinstance(value, bool) or not isinstance(value, int) or not -(2**31) <= value < 2**31:
                _record_issue(issues, "postgres_int32_out_of_range")
        elif check.startswith("scan_max_string_length_"):
            try:
                maximum = int(check.rsplit("_", 1)[1])
            except ValueError:
                _record_issue(issues, "invalid_column_audit_length_rule")
            else:
                if not isinstance(value, str):
                    _record_issue(issues, "non_text_value_for_text_column")
                elif len(value) > maximum:
                    _record_issue(issues, "target_text_length_exceeded")
        elif check == "parse_every_timestamp_and_reject_ambiguous_timezone":
            valid, code = _timestamp(value)
            if not valid:
                _record_issue(issues, code)
        elif check == "verify_every_value_is_zero_or_one":
            if isinstance(value, bool):
                continue
            if not isinstance(value, int) or value not in (0, 1):
                _record_issue(issues, "boolean_value_outside_zero_one")
        elif check == "parse_every_json_value_and_validate_expected_shape":
            try:
                parsed = json.loads(value) if isinstance(value, str) else value
            except (TypeError, json.JSONDecodeError):
                _record_issue(issues, "invalid_json_value")
                continue
            if column.get("value_transform") == EXPECTED_TRANSFORMS[("media_moderation_assets", "categories")]:
                if not isinstance(parsed, list) or any(
                    not isinstance(item, str) or not item.strip() for item in parsed
                ):
                    _record_issue(issues, "media_categories_not_string_array")
        elif check.startswith("scan_"):
            _record_issue(issues, "unsupported_column_audit_rule")

    if column.get("conversion") == "numeric_cast_validate_precision_and_range":
        if isinstance(value, bool) or not isinstance(value, (int, float)) or not math.isfinite(value):
            _record_issue(issues, "invalid_numeric_conversion")
        elif column.get("target_kind") == "integer":
            if not float(value).is_integer():
                _record_issue(issues, "fractional_value_for_integer_target")
            elif not -(2**31) <= int(value) < 2**31:
                _record_issue(issues, "numeric_integer_target_out_of_range")
    elif column.get("conversion") == "stringify_without_loss":
        if not isinstance(value, (str, int, float)) or isinstance(value, bool):
            _record_issue(issues, "value_cannot_be_stringified_without_loss")


def _validate_evidence(
    inventory: dict[str, Any],
    structural: dict[str, Any],
    column_audit: dict[str, Any],
    media: dict[str, Any],
) -> list[str]:
    errors: list[str] = []
    if inventory.get("format") != INVENTORY_FORMAT:
        errors.append("Unsupported SQLite inventory format.")
    if structural.get("format") != STRUCTURAL_FORMAT or structural.get("structural_preflight_passed") is not True:
        errors.append("Structural import preflight is missing or did not pass.")
    if column_audit.get("format") != COLUMN_AUDIT_FORMAT or column_audit.get("structural_column_audit_passed") is not True:
        errors.append("PHP-to-ORM column audit is missing or did not pass.")
    if media.get("format") != MEDIA_FORMAT or media.get("preflight_passed") is not True:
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


def _validate_contract_transforms(contract: dict[str, Any]) -> list[str]:
    errors: list[str] = []
    transforms = contract.get("column_value_transforms", {})
    for key, expected in EXPECTED_TRANSFORMS.items():
        actual = transforms.get(key[0], {}).get(key[1])
        if actual != expected:
            errors.append(f"Import contract transform changed or is missing: {key[0]}.{key[1]}")
    return errors


def _scan_columns(
    connection: sqlite3.Connection,
    column_audit: dict[str, Any],
) -> tuple[list[dict[str, Any]], dict[str, int]]:
    scan_reports: list[dict[str, Any]] = []
    all_issues: dict[str, int] = {}
    for table_report in column_audit.get("tables", []):
        table = table_report.get("source_table")
        if not isinstance(table, str) or not table:
            _record_issue(all_issues, "invalid_column_audit_table")
            continue
        columns = [
            item for item in table_report.get("mapped_columns", [])
            if item.get("requires_source_value_scan") is True
        ]
        if not columns:
            continue
        try:
            actual = {
                str(row["name"])
                for row in connection.execute(f"PRAGMA table_xinfo({_quote(table)})")
            }
        except sqlite3.Error:
            _record_issue(all_issues, "source_table_unreadable")
            continue
        selected = [item.get("source") for item in columns]
        if any(not isinstance(name, str) or name not in actual for name in selected):
            _record_issue(all_issues, "source_column_missing")
            continue

        per_column = {
            item["source"]: {"rows_scanned": 0, "null_values": 0, "issues": {}}
            for item in columns
        }
        projection = ", ".join(_quote(name) for name in selected)
        query = f"SELECT {projection} FROM {_quote(table)}"
        try:
            cursor = connection.execute(query)
            while batch := cursor.fetchmany(500):
                for row in batch:
                    for index, column in enumerate(columns):
                        name = column["source"]
                        value = row[index]
                        report = per_column[name]
                        report["rows_scanned"] += 1
                        if value is None:
                            report["null_values"] += 1
                        _check_column_value(column, value, report["issues"])
        except sqlite3.Error:
            _record_issue(all_issues, "source_column_scan_failed")
            continue

        for name, report in per_column.items():
            for code, count in report["issues"].items():
                _record_issue(all_issues, code, count)
            scan_reports.append(
                {
                    "source_table": table,
                    "source_column": name,
                    "rows_scanned": report["rows_scanned"],
                    "null_values": report["null_values"],
                    "issues": report["issues"],
                }
            )
    return scan_reports, all_issues


def _validate_media_rows(
    connection: sqlite3.Connection,
    media_report: dict[str, Any],
) -> tuple[dict[str, int], dict[str, int]]:
    counts: dict[str, int] = {
        "media_rows": 0,
        "approved_media": 0,
        "pending_media": 0,
        "rejected_media": 0,
        "memory_media_references": 0,
        "avatar_references": 0,
        "verified_avatar_files": 0,
    }
    issues: dict[str, int] = {}
    planned = media_report.get("planned_files", [])
    media_plans: dict[str, dict[str, Any]] = {}
    avatar_plans: dict[tuple[int, str], dict[str, Any]] = {}
    for item in planned:
        if not isinstance(item, dict):
            _record_issue(issues, "invalid_media_plan_entry")
            continue
        filename = item.get("legacy_filename")
        if item.get("kind") == "media" and isinstance(filename, str):
            if filename in media_plans:
                _record_issue(issues, "duplicate_media_plan_entry")
            media_plans[filename] = item
        elif item.get("kind") == "avatar" and isinstance(filename, str):
            user_id = item.get("user_id")
            if not isinstance(user_id, int):
                _record_issue(issues, "invalid_avatar_plan_owner")
                continue
            key = (user_id, filename)
            if key in avatar_plans:
                _record_issue(issues, "duplicate_avatar_plan_entry")
            avatar_plans[key] = item

    media_rows = connection.execute(
        "SELECT filename, sha256, status, mime FROM media_moderation_assets ORDER BY filename"
    ).fetchall()
    counts["media_rows"] = len(media_rows)
    seen_media: set[str] = set()
    for row in media_rows:
        filename = row["filename"]
        if not isinstance(filename, str) or not filename:
            _record_issue(issues, "invalid_media_filename")
            continue
        if filename in seen_media:
            _record_issue(issues, "duplicate_media_source_row")
            continue
        seen_media.add(filename)
        plan = media_plans.get(filename)
        if plan is None:
            _record_issue(issues, "media_row_missing_verified_file_plan")
            continue
        source_hash = row["sha256"]
        if not isinstance(source_hash, str) or plan.get("sha256") != source_hash or plan.get("checksum_verified") is not True:
            _record_issue(issues, "media_plan_hash_does_not_match_source")
        if plan.get("mime_type") != row["mime"]:
            _record_issue(issues, "media_plan_mime_does_not_match_source")
        status = str(row["status"] or "").strip().lower()
        expected_status = {"review": "pending", "pending": "pending", "approved": "approved", "rejected": "rejected"}.get(status)
        if expected_status is None or plan.get("status") != expected_status:
            _record_issue(issues, "media_plan_status_does_not_match_source")
        elif expected_status == "approved":
            counts["approved_media"] += 1
        elif expected_status == "pending":
            counts["pending_media"] += 1
        elif expected_status == "rejected":
            counts["rejected_media"] += 1
        try:
            expected_name = _stored_name(filename)
        except ValueError:
            _record_issue(issues, "unsupported_media_target_extension")
        else:
            if plan.get("stored_name") != expected_name:
                _record_issue(issues, "media_target_name_does_not_match_contract")
    if set(media_plans) != seen_media:
        _record_issue(issues, "media_plan_contains_unmatched_rows", len(set(media_plans) - seen_media))

    memory_rows = connection.execute(
        "SELECT media_url FROM memories WHERE media_url IS NOT NULL AND media_url != ''"
    ).fetchall()
    for row in memory_rows:
        try:
            filename = _url_filename(row["media_url"])
        except ValueError:
            _record_issue(issues, "invalid_memory_media_url")
            continue
        if filename not in media_plans:
            _record_issue(issues, "memory_media_unmapped")
        elif media_plans[filename].get("status") != "approved":
            _record_issue(issues, "memory_media_not_approved")
        else:
            counts["memory_media_references"] += 1

    avatar_rows = connection.execute(
        "SELECT id, avatar_url FROM users WHERE avatar_url IS NOT NULL AND avatar_url != ''"
    ).fetchall()
    matched_avatar_plans: set[tuple[int, str]] = set()
    for row in avatar_rows:
        try:
            filename = _url_filename(row["avatar_url"])
        except ValueError:
            _record_issue(issues, "invalid_avatar_url")
            continue
        user_id = int(row["id"])
        match = AVATAR_OWNER_RE.match(filename or "")
        if match is None or int(match.group(1)) != user_id:
            _record_issue(issues, "avatar_owner_mismatch")
            continue
        plan = avatar_plans.get((user_id, filename))
        if plan is None:
            _record_issue(issues, "avatar_missing_verified_file_plan")
            continue
        if plan.get("checksum_computed") is not True:
            _record_issue(issues, "avatar_checksum_not_computed")
        try:
            expected_avatar_name = _stored_name(filename)
        except ValueError:
            _record_issue(issues, "unsupported_avatar_target_extension")
        else:
            if plan.get("stored_name") != expected_avatar_name:
                _record_issue(issues, "avatar_target_name_does_not_match_contract")
        matched_avatar_plans.add((user_id, filename))
        counts["avatar_references"] += 1
        counts["verified_avatar_files"] += 1

    if set(avatar_plans) != matched_avatar_plans:
        _record_issue(issues, "avatar_plan_contains_unmatched_rows", len(set(avatar_plans) - matched_avatar_plans))

    if media_report.get("source_media_rows") != counts["media_rows"]:
        _record_issue(issues, "media_report_source_row_count_mismatch")
    if media_report.get("verified_media_files") != counts["media_rows"]:
        _record_issue(issues, "media_report_verified_file_count_mismatch")
    if media_report.get("verified_memory_media_references") != counts["memory_media_references"]:
        _record_issue(issues, "media_report_memory_reference_count_mismatch")
    if media_report.get("verified_avatar_files") != counts["verified_avatar_files"]:
        _record_issue(issues, "media_report_avatar_count_mismatch")
    if media_report.get("nonempty_avatar_references") != counts["avatar_references"]:
        _record_issue(issues, "media_report_avatar_reference_count_mismatch")

    return counts, issues


def build_value_preflight(
    database_path: str | Path,
    *,
    inventory: dict[str, Any],
    structural_report: dict[str, Any],
    column_audit: dict[str, Any],
    media_report: dict[str, Any],
    contract: dict[str, Any] | None = None,
) -> dict[str, Any]:
    """Build a privacy-preserving value scan report against one offline snapshot."""
    source = Path(database_path).expanduser().resolve(strict=True)
    if not source.is_file():
        raise ValueError("The SQLite snapshot path must refer to a file.")
    selected_contract = contract or json.loads(CONTRACT_PATH.read_text(encoding="utf-8"))
    errors = _validate_evidence(inventory, structural_report, column_audit, media_report)
    errors.extend(_validate_contract_transforms(selected_contract))

    before = source.stat()
    actual_inventory = build_inventory(source)
    if actual_inventory.get("schema_sha256") != inventory.get("schema_sha256"):
        errors.append("Supplied inventory does not match the SQLite snapshot schema and rows.")
    if actual_inventory.get("tables") != inventory.get("tables"):
        errors.append("Supplied inventory table metadata or row fingerprints do not match the snapshot.")
    if actual_inventory.get("summary") != inventory.get("summary"):
        errors.append("Supplied inventory summary does not match the SQLite snapshot.")
    if actual_inventory.get("sqlite") != inventory.get("sqlite"):
        errors.append("Supplied inventory integrity evidence does not match the SQLite snapshot.")
    after_inventory = source.stat()
    if (before.st_size, before.st_mtime_ns) != (after_inventory.st_size, after_inventory.st_mtime_ns):
        errors.append("Offline SQLite snapshot changed while inventory was being verified.")

    connection = sqlite3.connect(f"{source.as_uri()}?mode=ro", uri=True)
    connection.row_factory = sqlite3.Row
    scan_reports: list[dict[str, Any]] = []
    scan_issues: dict[str, int] = {}
    media_counts: dict[str, int] = {}
    media_issues: dict[str, int] = {}
    try:
        connection.execute("PRAGMA query_only = ON")
        connection.execute("PRAGMA busy_timeout = 5000")
        connection.execute("BEGIN")
        scan_reports, scan_issues = _scan_columns(connection, column_audit)
        try:
            media_counts, media_issues = _validate_media_rows(connection, media_report)
        except sqlite3.Error:
            media_issues = {"media_source_tables_unreadable": 1}
    finally:
        connection.close()

    all_issues: dict[str, int] = {}
    for source_issues in (scan_issues, media_issues):
        for code, count in source_issues.items():
            _record_issue(all_issues, code, count)

    table_audits = {
        item.get("name"): item.get("row_count")
        for item in actual_inventory.get("tables", [])
        if isinstance(item, dict)
    }
    source_table_mismatches: list[str] = []
    for mapping in selected_contract.get("mappings", []):
        source_table = mapping.get("source")
        expected = next(
            (item.get("row_count") for item in inventory.get("tables", []) if item.get("name") == source_table),
            None,
        )
        observed = table_audits.get(source_table)
        if expected is None or observed != expected:
            source_table_mismatches.append(str(source_table))
    if source_table_mismatches:
        errors.append("One or more contracted source-table row counts are missing or changed.")

    passed = not errors and not all_issues
    media_report_sha256 = hashlib.sha256(
        json.dumps(
            media_report,
            ensure_ascii=False,
            sort_keys=True,
            separators=(",", ":"),
        ).encode("utf-8")
    ).hexdigest()
    return {
        "format": FORMAT,
        "database_open_mode": "read_only_query_only_transaction",
        "source_inventory_verified": actual_inventory.get("schema_sha256") == inventory.get("schema_sha256")
        and actual_inventory.get("tables") == inventory.get("tables"),
        "source_schema_sha256": actual_inventory.get("schema_sha256"),
        "media_report_sha256": media_report_sha256,
        "source_table_count": len(table_audits),
        "source_total_rows": actual_inventory.get("summary", {}).get("total_rows"),
        "source_table_row_counts_verified": not source_table_mismatches,
        "scanned_columns": len(scan_reports),
        "column_scans": scan_reports,
        "session_token_plan": {
            "source_rows": next((item["rows_scanned"] for item in scan_reports if item["source_table"] == "sessions" and item["source_column"] == "token"), 0),
            "plan": "Preserve valid SHA-256 digests; hash every other exact legacy token as UTF-8 bytes.",
            "token_values_exported": False,
        },
        "timestamp_policy": "Timezone-aware ISO timestamps only; naive values are blockers until the PHP source timezone is proven.",
        "media_reconciliation": media_counts,
        "issues": [{"code": code, "count": count} for code, count in sorted(all_issues.items())],
        "errors": errors,
        "preflight_passed": passed,
        "database_modified": False,
        "media_copied_or_renamed": False,
        "postgresql_connected": False,
        "records_imported": False,
        "row_values_exported": False,
        "rehearsal_ready": False,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Validate BENApp SQLite source values against inventory, schema and media evidence without importing."
    )
    parser.add_argument("database", help="Offline, transactionally consistent SQLite snapshot.")
    parser.add_argument("--acknowledge-offline-backup", action="store_true")
    parser.add_argument("--inventory", required=True, help="Output from sqlite_inventory.py.")
    parser.add_argument("--structural-report", required=True, help="Output from sqlite_import_preflight.py.")
    parser.add_argument("--column-audit", required=True, help="Output from sqlite_schema_column_audit.py.")
    parser.add_argument("--media-report", required=True, help="Output from sqlite_media_preflight.py.")
    parser.add_argument("--output", help="Optional JSON report destination.")
    args = parser.parse_args(argv)

    if not args.acknowledge_offline_backup:
        print("Refusing to inspect a database not explicitly identified as an offline backup.", file=sys.stderr)
        return 2

    source = Path(args.database).expanduser().resolve()
    evidence_paths = [
        Path(args.inventory).expanduser().resolve(),
        Path(args.structural_report).expanduser().resolve(),
        Path(args.column_audit).expanduser().resolve(),
        Path(args.media_report).expanduser().resolve(),
    ]
    target = Path(args.output).expanduser().resolve() if args.output else None
    if target is not None and (target == source or target in evidence_paths):
        print("Report output must not overwrite the database or an evidence input.", file=sys.stderr)
        return 2

    try:
        report = build_value_preflight(
            source,
            inventory=_load_json(evidence_paths[0]),
            structural_report=_load_json(evidence_paths[1]),
            column_audit=_load_json(evidence_paths[2]),
            media_report=_load_json(evidence_paths[3]),
        )
    except (OSError, sqlite3.Error, json.JSONDecodeError, ValueError) as error:
        print(f"SQLite value preflight failed: {error}", file=sys.stderr)
        return 2

    rendered = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    if target is None:
        sys.stdout.write(rendered)
    else:
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(rendered, encoding="utf-8")
    return 0 if report["preflight_passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
