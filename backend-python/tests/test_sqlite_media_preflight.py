from __future__ import annotations

import hashlib
import sqlite3
from pathlib import Path

from scripts.sqlite_media_preflight import build_media_preflight, main


def _snapshot(
    path: Path,
    *,
    media_rows: list[tuple[str, str, str, str]],
    memory_urls: list[str],
    avatar_rows: list[tuple[int, str]],
) -> None:
    with sqlite3.connect(path) as connection:
        connection.executescript(
            """
            CREATE TABLE media_moderation_assets (
                filename TEXT NOT NULL,
                sha256 TEXT NOT NULL,
                status TEXT NOT NULL,
                mime TEXT NOT NULL
            );
            CREATE TABLE memories (media_url TEXT);
            CREATE TABLE users (id INTEGER PRIMARY KEY, avatar_url TEXT);
            """
        )
        connection.executemany(
            "INSERT INTO media_moderation_assets(filename, sha256, status, mime) VALUES (?, ?, ?, ?)",
            media_rows,
        )
        connection.executemany(
            "INSERT INTO memories(media_url) VALUES (?)",
            [(url,) for url in memory_urls],
        )
        connection.executemany(
            "INSERT INTO users(id, avatar_url) VALUES (?, ?)",
            avatar_rows,
        )


def _digest(content: bytes) -> str:
    return hashlib.sha256(content).hexdigest()


def test_media_preflight_verifies_files_urls_and_legacy_review_status(tmp_path: Path) -> None:
    database = tmp_path / "offline-copy.sqlite"
    approved = tmp_path / "storage" / "media"
    quarantine = tmp_path / "storage" / "media_quarantine"
    avatars = tmp_path / "public" / "uploads" / "avatars"
    approved.mkdir(parents=True)
    quarantine.mkdir(parents=True)
    avatars.mkdir(parents=True)

    approved_name = "u_7_media-a.jpg"
    pending_name = "u_8_media-b.mp4"
    avatar_name = "u_7_avatar-c.png"
    approved_bytes = b"\xff\xd8\xff" + b"approved image bytes"
    pending_bytes = b"\x00\x00\x00\x18ftypisom" + b"pending video bytes"
    avatar_bytes = b"\x89PNG\r\n\x1a\n" + b"avatar image bytes"
    (approved / approved_name).write_bytes(approved_bytes)
    (quarantine / pending_name).write_bytes(pending_bytes)
    (avatars / avatar_name).write_bytes(avatar_bytes)

    _snapshot(
        database,
        media_rows=[
            (approved_name, _digest(approved_bytes), "approved", "image/jpeg"),
            (pending_name, _digest(pending_bytes), "review", "video/mp4"),
        ],
        memory_urls=[
            f"/uploads/media/{approved_name}",
            f"https://legacy.example/uploads/media/{approved_name}?v=1",
        ],
        avatar_rows=[(7, f"/uploads/avatars/{avatar_name}")],
    )

    report = build_media_preflight(
        database,
        media_roots={
            "approved_media": approved,
            "quarantine_media": quarantine,
            "avatars": avatars,
        },
    )

    assert report["preflight_passed"] is True
    assert report["database_open_mode"] == "read_only_query_only"
    assert report["source_media_rows"] == 2
    assert report["verified_media_files"] == 2
    assert report["verified_memory_media_references"] == 2
    assert report["verified_avatar_files"] == 1
    assert report["database_modified"] is False
    assert report["media_copied_or_renamed"] is False
    assert report["postgresql_connected"] is False
    assert report["records_imported"] is False
    assert report["rehearsal_ready"] is False
    planned = {item["legacy_filename"]: item for item in report["planned_files"]}
    assert planned[approved_name]["status"] == "approved"
    assert planned[pending_name]["status"] == "pending"
    assert planned[pending_name]["source_root"] == "quarantine_media"
    assert planned[avatar_name]["kind"] == "avatar"
    assert planned[avatar_name]["user_id"] == 7
    assert planned[approved_name]["mime_type"] == "image/jpeg"
    assert planned[avatar_name]["mime_type"] == "image/png"
    assert all(item["checksum_verified"] for item in report["planned_files"] if item["kind"] == "media")


def test_media_preflight_blocks_missing_file_hash_mismatch_and_unmapped_url(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline-copy.sqlite"
    approved = tmp_path / "media"
    approved.mkdir()
    filename = "u_7_missing.jpg"
    existing_name = "u_7_existing.jpg"
    existing_bytes = b"actual bytes"
    (approved / existing_name).write_bytes(existing_bytes)
    _snapshot(
        database,
        media_rows=[
            (filename, "a" * 64, "approved", "image/jpeg"),
            (existing_name, "b" * 64, "approved", "image/jpeg"),
        ],
        memory_urls=[
            f"/uploads/media/{filename}",
            "/uploads/media/not-in-database.jpg",
        ],
        avatar_rows=[],
    )

    report = build_media_preflight(
        database,
        media_roots={"approved_media": approved},
    )

    assert report["preflight_passed"] is False
    codes = {item["code"] for item in report["errors"]}
    assert "source_file_missing" in codes
    assert "media_sha256_mismatch" in codes
    assert "memory_media_unmapped" in codes
    assert report["verified_media_files"] == 0


def test_media_preflight_rejects_avatar_filename_owned_by_another_user(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline-copy.sqlite"
    avatars = tmp_path / "avatars"
    media = tmp_path / "media"
    avatars.mkdir()
    media.mkdir()
    filename = "u_99_avatar.jpg"
    (avatars / filename).write_bytes(b"avatar")
    _snapshot(
        database,
        media_rows=[],
        memory_urls=[],
        avatar_rows=[(7, f"/uploads/avatars/{filename}")],
    )

    report = build_media_preflight(database, media_roots={"approved_media": media, "avatars": avatars})

    assert report["preflight_passed"] is False
    assert any(item["code"] == "avatar_owner_mismatch" for item in report["errors"])
    assert report["verified_avatar_files"] == 0


def test_media_preflight_requires_a_media_root_and_known_root_labels(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline-copy.sqlite"
    _snapshot(database, media_rows=[], memory_urls=[], avatar_rows=[])

    try:
        build_media_preflight(database, media_roots={"avatars": tmp_path})
    except ValueError as error:
        assert "At least one" in str(error)
    else:
        raise AssertionError("An avatar-only root must not satisfy the media-root requirement.")

    try:
        build_media_preflight(database, media_roots={"unexpected": tmp_path})
    except ValueError as error:
        assert "Unknown media root" in str(error)
    else:
        raise AssertionError("Unknown media roots must be rejected.")


def test_cli_requires_explicit_offline_backup_acknowledgement(tmp_path: Path) -> None:
    database = tmp_path / "offline-copy.sqlite"
    _snapshot(database, media_rows=[], memory_urls=[], avatar_rows=[])

    assert main([str(database), "--approved-media-root", str(tmp_path)]) == 2


def test_media_preflight_blocks_extensions_not_served_by_python_api(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline-copy.sqlite"
    approved = tmp_path / "media"
    approved.mkdir()
    filename = "u_7_photo.jpeg"
    content = b"\xff\xd8\xff" + b"jpeg bytes"
    (approved / filename).write_bytes(content)
    _snapshot(
        database,
        media_rows=[(filename, _digest(content), "approved", "image/jpeg")],
        memory_urls=[f"/uploads/media/{filename}"],
        avatar_rows=[],
    )

    report = build_media_preflight(
        database,
        media_roots={"approved_media": approved},
    )

    assert report["preflight_passed"] is False
    assert any(
        item["code"] == "unsupported_target_media_extension"
        for item in report["errors"]
    )
    assert report["unmatched_physical_file_count"] == 1


def test_media_preflight_reports_physical_files_without_database_rows(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline-copy.sqlite"
    approved = tmp_path / "media"
    approved.mkdir()
    (approved / "u_7_orphan.png").write_bytes(b"unreferenced source file")
    _snapshot(database, media_rows=[], memory_urls=[], avatar_rows=[])

    report = build_media_preflight(
        database,
        media_roots={"approved_media": approved},
    )

    assert report["preflight_passed"] is False
    assert report["physical_files_scanned"] == 1
    assert report["unmatched_physical_file_count"] == 1
    assert report["unmatched_physical_files"] == [
        {"source_root": "approved_media", "legacy_filename": "u_7_orphan.png"}
    ]
    assert any(
        item["code"] == "unmatched_physical_file"
        for item in report["errors"]
    )



def test_media_preflight_blocks_legacy_mime_that_disagrees_with_file_signature(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline-copy.sqlite"
    approved = tmp_path / "media"
    approved.mkdir()
    filename = "u_7_signature.jpg"
    content = b"\xff\xd8\xff" + b"valid jpeg signature"
    (approved / filename).write_bytes(content)
    _snapshot(
        database,
        media_rows=[(filename, _digest(content), "approved", "image/png")],
        memory_urls=[f"/uploads/media/{filename}"],
        avatar_rows=[],
    )

    report = build_media_preflight(
        database,
        media_roots={"approved_media": approved},
    )

    assert report["preflight_passed"] is False
    assert any(
        item["code"] == "media_mime_signature_mismatch"
        for item in report["errors"]
    )


def test_media_preflight_blocks_avatar_extension_that_disagrees_with_signature(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline-copy.sqlite"
    approved = tmp_path / "media"
    avatars = tmp_path / "avatars"
    approved.mkdir()
    avatars.mkdir()
    filename = "u_7_avatar.png"
    content = b"\xff\xd8\xff" + b"jpeg renamed as png"
    (avatars / filename).write_bytes(content)
    _snapshot(
        database,
        media_rows=[],
        memory_urls=[],
        avatar_rows=[(7, f"/uploads/avatars/{filename}")],
    )

    report = build_media_preflight(
        database,
        media_roots={"approved_media": approved, "avatars": avatars},
    )

    assert report["preflight_passed"] is False
    assert any(
        item["code"] == "avatar_extension_signature_mismatch"
        for item in report["errors"]
    )



def test_media_preflight_blocks_same_target_name_across_media_and_avatar_roots(
    tmp_path: Path,
) -> None:
    database = tmp_path / "offline-copy.sqlite"
    approved = tmp_path / "media"
    avatars = tmp_path / "avatars"
    approved.mkdir()
    avatars.mkdir()
    filename = "u_7_shared.jpg"
    media_bytes = b"\xff\xd8\xff" + b"approved media contents"
    avatar_bytes = b"\xff\xd8\xff" + b"different avatar contents"
    (approved / filename).write_bytes(media_bytes)
    (avatars / filename).write_bytes(avatar_bytes)
    _snapshot(
        database,
        media_rows=[(filename, _digest(media_bytes), "approved", "image/jpeg")],
        memory_urls=[f"/uploads/media/{filename}"],
        avatar_rows=[(7, f"/uploads/avatars/{filename}")],
    )

    report = build_media_preflight(
        database,
        media_roots={"approved_media": approved, "avatars": avatars},
    )

    assert report["preflight_passed"] is False
    assert any(
        item["code"] == "target_filename_collision"
        for item in report["errors"]
    )
