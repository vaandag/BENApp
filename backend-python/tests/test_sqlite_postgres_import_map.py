from __future__ import annotations

import json
import re
from pathlib import Path


REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
PHP_MIGRATION_FILES = (
    "backend/modules/identity/migrations.php",
    "backend/modules/memories/migrations.php",
    "backend/modules/social/migrations.php",
    "backend/modules/connect/migrations.php",
    "backend/modules/trust/migrations.php",
    "backend/modules/economy/migrations.php",
    "backend/modules/world/migrations.php",
)
CREATE_TABLE = re.compile(
    r"""CREATE\s+TABLE(?:\s+IF\s+NOT\s+EXISTS)?\s+["'`]?([A-Za-z_][A-Za-z0-9_]*)""",
    re.IGNORECASE,
)


def _php_domain_tables() -> set[str]:
    tables: set[str] = set()
    for relative_path in PHP_MIGRATION_FILES:
        source = (REPOSITORY_ROOT / relative_path).read_text(encoding="utf-8")
        tables.update(match.group(1) for match in CREATE_TABLE.finditer(source))
    return tables


def _documented_source_tables(import_map: str) -> set[str]:
    documented: set[str] = set()
    inside_mapping = False
    for line in import_map.splitlines():
        if line.startswith("| PHP / SQLite source |"):
            inside_mapping = True
            continue
        if inside_mapping and not line.startswith("|"):
            break
        if not inside_mapping or line.startswith("|---"):
            continue
        cells = line.split("|")
        if len(cells) < 4:
            continue
        source_cell = cells[1]
        documented.update(re.findall(r"[A-Za-z_][A-Za-z0-9_]*", source_cell))
    return documented


def test_import_map_covers_every_php_domain_table() -> None:
    import_map_path = REPOSITORY_ROOT / "backend-python/SQLITE_POSTGRES_IMPORT_MAP.md"
    import_map = import_map_path.read_text(encoding="utf-8")

    source_tables = _php_domain_tables()
    mapped_tables = _documented_source_tables(import_map)
    missing = sorted(source_tables - mapped_tables)
    unknown = sorted(mapped_tables - source_tables - {"schema_migrations"})

    assert not missing, f"PHP domain tables missing from import map: {missing}"
    assert not unknown, f"Unknown source table names in import map: {unknown}"
    assert "schema_migrations" in mapped_tables


def test_special_mappings_and_non_replay_rules_are_documented() -> None:
    import_map = (
        REPOSITORY_ROOT / "backend-python/SQLITE_POSTGRES_IMPORT_MAP.md"
    ).read_text(encoding="utf-8")

    required_contracts = (
        "media_moderation_assets",
        "notification_push_deliveries",
        "sha256:",
        "media_quarantine",
        "avatars",
        "Do not re-send notifications",
        "Do not copy this table into Alembic",
        "do not fabricate historical XP events",
    )
    missing = [item for item in required_contracts if item not in import_map]
    assert not missing, f"Import map is missing special-case rules: {missing}"

def test_machine_readable_contract_covers_every_php_domain_table() -> None:
    contract_path = REPOSITORY_ROOT / "backend-python/sqlite_postgres_import_contract.json"
    contract = json.loads(contract_path.read_text(encoding="utf-8"))
    mappings = contract["mappings"]
    mapped_sources = [item["source"] for item in mappings]
    expected_sources = _php_domain_tables()

    assert len(mapped_sources) == len(set(mapped_sources)) == 46
    assert set(mapped_sources) == expected_sources
    assert contract["source"]["expected_domain_table_count"] == len(expected_sources)
    assert "schema_migrations" in contract["source"]["system_tables"]
    assert "schema_migrations" not in mapped_sources

    target_only = {
        item["table"] for item in contract["target"]["target_only_tables"]
    }
    mapped_targets = {item["target"] for item in mappings}
    assert target_only == {
        "notification_push_deliveries",
        "xp_ledger",
        "user_badges",
        "legacy_import_runs",
    }
    assert not (target_only & mapped_targets)
    assert any(
        item["source"] == "media_moderation_assets"
        and item["target"] == "media_assets"
        and item["strategy"] == "transform"
        for item in mappings
    )

