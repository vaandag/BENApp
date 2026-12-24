from __future__ import annotations

import json
from pathlib import Path

from app.models import Base
from scripts.sqlite_import_preflight import (
    build_preflight_report,
    load_contract,
    main,
)


def _inventory() -> dict:
    contract = load_contract()
    names = [item["source"] for item in contract["mappings"]]
    names.extend(contract["source"]["system_tables"])
    tables = [
        {
            "name": name,
            "row_count": 0,
            "rows_sha256": "a" * 64,
        }
        for name in sorted(names)
    ]
    return {
        "format": "benapp-sqlite-inventory/v1",
        "schema_sha256": "b" * 64,
        "sqlite": {
            "quick_check": ["ok"],
            "foreign_key_violation_count": 0,
        },
        "tables": tables,
        "summary": {
            "table_count": len(tables),
            "total_rows": 0,
            "integrity_ok": True,
            "foreign_keys_ok": True,
        },
    }


def test_contract_covers_all_php_tables_and_real_python_orm_targets() -> None:
    contract = load_contract()
    mappings = contract["mappings"]
    source_tables = {item["source"] for item in mappings}
    target_tables = {item["target"] for item in mappings}

    assert len(mappings) == 46
    assert len(source_tables) == 46
    assert "schema_migrations" in contract["source"]["system_tables"]
    assert "schema_migrations" not in source_tables
    assert "media_moderation_assets" in source_tables
    assert "media_assets" in target_tables
    assert any(
        item["table"] == "notification_push_deliveries"
        for item in contract["target"]["target_only_tables"]
    )
    assert target_tables <= set(Base.metadata.tables)
    target_only = {
        item["table"] for item in contract["target"]["target_only_tables"]
    }
    assert target_only == {
        "notification_push_deliveries",
        "xp_ledger",
        "user_badges",
        "legacy_import_runs",
    }
    assert target_only <= set(Base.metadata.tables)


def test_structural_preflight_passes_complete_healthy_inventory() -> None:
    report = build_preflight_report(_inventory())

    assert report["structural_preflight_passed"] is True
    assert report["import_performed"] is False
    assert report["rehearsal_ready"] is False
    assert report["source_domain_tables_expected"] == 46
    assert report["source_domain_tables_observed"] == 46
    assert report["missing_source_tables"] == []
    assert report["unknown_source_tables"] == []
    assert report["missing_target_tables"] == []
    assert report["target_only_tables_required"] == 4
    assert report["target_only_tables_verified"] == 4
    assert report["integrity_ok"] is True
    assert report["foreign_keys_ok"] is True


def test_structural_preflight_blocks_missing_and_unknown_tables() -> None:
    inventory = _inventory()
    inventory["tables"] = [
        table
        for table in inventory["tables"]
        if table["name"] != "coin_ledger"
    ]
    inventory["tables"].append(
        {"name": "unmapped_legacy_table", "row_count": 2, "rows_sha256": "c" * 64}
    )

    report = build_preflight_report(inventory)

    assert report["structural_preflight_passed"] is False
    assert report["missing_source_tables"] == ["coin_ledger"]
    assert report["unknown_source_tables"] == ["unmapped_legacy_table"]


def test_structural_preflight_blocks_missing_target_orm_table() -> None:
    report = build_preflight_report(_inventory(), target_tables={"users"})

    assert report["structural_preflight_passed"] is False
    assert "account_deletion_codes" in report["missing_target_tables"]


def test_structural_preflight_requires_all_python_only_target_tables() -> None:
    available = set(Base.metadata.tables) - {"user_badges"}
    report = build_preflight_report(_inventory(), target_tables=available)

    assert report["structural_preflight_passed"] is False
    assert report["missing_target_tables"] == ["user_badges"]
    assert report["target_only_tables_verified"] == 3


def test_structural_preflight_blocks_inconsistent_inventory_summary() -> None:
    inventory = _inventory()
    inventory["summary"]["total_rows"] = 999
    inventory["schema_sha256"] = "invalid"

    report = build_preflight_report(inventory)

    assert report["structural_preflight_passed"] is False
    assert any("total_rows" in error for error in report["errors"])
    assert any("schema_sha256" in error for error in report["errors"])


def test_structural_preflight_blocks_integrity_and_checksum_problems() -> None:
    inventory = _inventory()
    inventory["summary"]["integrity_ok"] = False
    inventory["sqlite"]["quick_check"] = ["database disk image is malformed"]
    inventory["summary"]["foreign_keys_ok"] = False
    inventory["sqlite"]["foreign_key_violation_count"] = 1
    inventory["tables"][0]["rows_sha256"] = "not-a-checksum"

    report = build_preflight_report(inventory)

    assert report["structural_preflight_passed"] is False
    assert report["integrity_ok"] is False
    assert report["foreign_keys_ok"] is False
    assert any("quick_check" in error for error in report["errors"])
    assert any("foreign_key_check" in error for error in report["errors"])
    assert any("rows_sha256" in error for error in report["errors"])


def test_cli_writes_a_metadata_only_preflight_report(tmp_path: Path) -> None:
    inventory_path = tmp_path / "inventory.json"
    output_path = tmp_path / "preflight.json"
    inventory_path.write_text(
        json.dumps(_inventory(), ensure_ascii=False),
        encoding="utf-8",
    )

    assert main([str(inventory_path), "--output", str(output_path)]) == 0

    report = json.loads(output_path.read_text(encoding="utf-8"))
    assert report["structural_preflight_passed"] is True
    assert report["import_performed"] is False
    assert report["rehearsal_ready"] is False
    assert len(report["table_audits"]) == 46


def test_cli_refuses_to_overwrite_its_inventory_input(tmp_path: Path) -> None:
    inventory_path = tmp_path / "inventory.json"
    inventory_path.write_text(json.dumps(_inventory()), encoding="utf-8")
    before = inventory_path.read_text(encoding="utf-8")

    assert main([str(inventory_path), "--output", str(inventory_path)]) == 2
    assert inventory_path.read_text(encoding="utf-8") == before
