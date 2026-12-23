from __future__ import annotations

import asyncio
import hashlib
from pathlib import Path

import pytest
import scripts.sqlite_postgres_import as postgres_import

from scripts.sqlite_postgres_import import (
    ImportSafetyError,
    _copy_one_media,
    _media_destination,
    _validate_target_url,
    _validate_target_media_root,
)


def test_local_staging_database_url_is_explicit_asyncpg_target() -> None:
    url = _validate_target_url("postgresql://user:secret@localhost:5432/benapp_staging")
    assert url.drivername == "postgresql+asyncpg"
    assert url.host == "localhost"
    assert url.database == "benapp_staging"


def test_production_and_unmarked_remote_database_targets_are_rejected() -> None:
    with pytest.raises(ImportSafetyError, match="Production"):
        _validate_target_url("postgresql://user:secret@api.bicanem.store:5432/staging")

    with pytest.raises(ImportSafetyError, match="allow-remote"):
        _validate_target_url("postgresql://user:secret@db.example.net:5432/benapp_staging")


def test_remote_database_requires_staging_name_and_explicit_opt_in() -> None:
    with pytest.raises(ImportSafetyError, match="database name"):
        _validate_target_url(
            "postgresql://user:secret@db.example.net:5432/benapp",
            allow_remote=True,
        )

    url = _validate_target_url(
        "postgresql://user:secret@db.example.net:5432/benapp_staging",
        allow_remote=True,
    )
    assert url.drivername == "postgresql+asyncpg"


def test_pending_and_rejected_media_go_to_private_quarantine(tmp_path: Path) -> None:
    root = tmp_path / "media"
    assert _media_destination(
        root,
        {"kind": "media", "status": "pending", "stored_name": "pending.mp4"},
    ) == root / ".quarantine" / "pending.mp4"
    assert _media_destination(
        root,
        {"kind": "media", "status": "rejected", "stored_name": "rejected.jpg"},
    ) == root / ".quarantine" / "rejected.jpg"


def test_approved_media_and_avatars_go_to_normal_media_root(tmp_path: Path) -> None:
    root = tmp_path / "media"
    assert _media_destination(
        root,
        {"kind": "media", "status": "approved", "stored_name": "approved.mp4"},
    ) == root / "approved.mp4"
    assert _media_destination(
        root,
        {"kind": "avatar", "status": "approved", "stored_name": "avatar.webp"},
    ) == root / "avatar.webp"


def test_media_copy_verifies_size_and_hash_and_is_idempotent(tmp_path: Path) -> None:
    source = tmp_path / "source.mp4"
    source.write_bytes(b"verified media bytes")
    digest = hashlib.sha256(source.read_bytes()).hexdigest()
    target = tmp_path / "target" / "copy.mp4"

    assert _copy_one_media(
        source,
        target,
        expected_size=source.stat().st_size,
        expected_sha256=digest,
    ) is True
    assert target.read_bytes() == source.read_bytes()
    assert _copy_one_media(
        source,
        target,
        expected_size=source.stat().st_size,
        expected_sha256=digest,
    ) is False


def test_media_copy_refuses_changed_source_and_different_existing_target(tmp_path: Path) -> None:
    source = tmp_path / "source.mp4"
    source.write_bytes(b"first")
    target = tmp_path / "target" / "copy.mp4"
    target.parent.mkdir()

    with pytest.raises(ImportSafetyError, match="changed after preflight"):
        _copy_one_media(
            source,
            target,
            expected_size=99,
            expected_sha256="0" * 64,
        )
    assert not target.exists()

    target.write_bytes(b"different")
    with pytest.raises(ImportSafetyError, match="differs from verified source"):
        _copy_one_media(
            source,
            target,
            expected_size=source.stat().st_size,
            expected_sha256=hashlib.sha256(source.read_bytes()).hexdigest(),
        )


def test_media_plan_rejects_path_traversal_and_unknown_status(tmp_path: Path) -> None:
    with pytest.raises(ImportSafetyError, match="unsafe"):
        _media_destination(
            tmp_path,
            {"kind": "media", "status": "approved", "stored_name": "../escape.mp4"},
        )
    with pytest.raises(ImportSafetyError, match="unsupported"):
        _media_destination(
            tmp_path,
            {"kind": "media", "status": "unknown", "stored_name": "file.mp4"},
        )


def test_target_media_root_must_be_empty_staging_directory(tmp_path: Path) -> None:
    source_root = tmp_path / "legacy-media"
    source_root.mkdir()
    target = tmp_path / "benapp-staging-media"

    resolved = _validate_target_media_root(target, {"legacy_media": source_root})
    assert resolved == target.resolve()

    target.mkdir()
    (target / ".quarantine").mkdir()
    assert _validate_target_media_root(
        target, {"legacy_media": source_root}
    ) == target.resolve()

    (target / ".quarantine" / "unexpected.bin").write_bytes(b"existing")
    with pytest.raises(ImportSafetyError, match="no existing files or symlinks"):
        _validate_target_media_root(target, {"legacy_media": source_root})


def test_target_media_root_refuses_source_overlap_and_ambiguous_path(tmp_path: Path) -> None:
    source_root = tmp_path / "legacy-media"
    source_root.mkdir()

    with pytest.raises(ImportSafetyError, match="must visibly identify"):
        _validate_target_media_root(
            tmp_path.parent.parent / "new-python-media",
            {"legacy_media": source_root},
        )

    with pytest.raises(ImportSafetyError, match="separate from source root"):
        _validate_target_media_root(source_root / "benapp-staging-media", {"legacy_media": source_root})



def test_report_write_failure_does_not_claim_committed_import_was_rolled_back(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
    capsys: pytest.CaptureFixture[str],
) -> None:
    monkeypatch.setenv(
        "BEN_IMPORT_TARGET_URL",
        "postgresql+asyncpg://benapp:secret@localhost:5432/benapp_staging",
    )
    report = {
        "source_inventory_sha256": "a" * 64,
        "database_transaction_committed": True,
        "records_imported": True,
    }
    monkeypatch.setattr(
        postgres_import,
        "_run_import",
        lambda args: asyncio.sleep(0, result=report),
    )

    def run_and_return(coro):
        coro.close()
        return report

    monkeypatch.setattr(postgres_import.asyncio, "run", run_and_return)

    def fail_report_write(path, value):
        raise OSError("synthetic report destination failure")

    monkeypatch.setattr(postgres_import, "_write_report", fail_report_write)

    result = postgres_import.main(
        [
            str(tmp_path / "offline.sqlite"),
            "--acknowledge-offline-backup",
            "--acknowledge-empty-staging-target",
            "--acknowledge-media-copy",
            "--inventory", str(tmp_path / "inventory.json"),
            "--structural-report", str(tmp_path / "structural.json"),
            "--column-audit", str(tmp_path / "columns.json"),
            "--value-report", str(tmp_path / "value.json"),
            "--media-report", str(tmp_path / "media.json"),
            "--target-media-root", str(tmp_path / "benapp-staging-media"),
            "--as-of", "2026-12-24T12:00:00+00:00",
            "--output", str(tmp_path / "report.json"),
        ]
    )

    captured = capsys.readouterr()
    assert result == 3
    assert "committed successfully" in captured.err
    assert "Do not retry the import" in captured.err
    assert "aaaaaaaaaaaaaaaa" in captured.err
    assert "rolled back" not in captured.err
