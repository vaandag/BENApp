from __future__ import annotations

import pytest

from scripts.sqlite_postgres_import import ImportSafetyError, _validate_target_url


@pytest.mark.parametrize(
    "url",
    [
        "postgresql://user:secret@localhost:5432/ben",
        "postgresql://user:secret@localhost:5432/benapp",
        "postgresql://user:secret@localhost:5432/benapp_prod_staging",
        "postgresql://user:secret@localhost:5432/benapp_production",
        "postgresql://user:secret@db.example.net:5432/benapp_dev_prod",
    ],
)
def test_importer_refuses_ambiguous_or_production_database_names(url: str) -> None:
    with pytest.raises(ImportSafetyError):
        _validate_target_url(url, allow_remote=True)


def test_importer_requires_staging_marker_even_for_local_database() -> None:
    with pytest.raises(ImportSafetyError, match="explicitly identify"):
        _validate_target_url("postgresql://user:secret@localhost:5432/benapp")

    assert _validate_target_url(
        "postgresql://user:secret@localhost:5432/benapp_migration_rehearsal"
    ).database == "benapp_migration_rehearsal"
