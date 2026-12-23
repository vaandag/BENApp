#!/usr/bin/env python3
"""Read-only SQLite/media reconciliation before a BENApp migration rehearsal.

The command expects a transactionally consistent OFFLINE SQLite backup and
separate copies of the legacy media directories. It never writes to the SQLite
database, copies/renames media, connects to PostgreSQL, or imports records.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sqlite3
import sys
from pathlib import Path
from typing import Any
from urllib.parse import unquote, urlsplit

FORMAT = "benapp-sqlite-media-preflight/v1"
SHA256_RE = re.compile(r"^[a-f0-9]{64}$")
TARGET_EXTENSIONS = {"jpg", "png", "webp", "mp4", "mov", "webm", "mp3", "m4a", "aac", "wav", "ogg", "flac"}
AVATAR_OWNER_RE = re.compile(r"^u_(\d+)_")
MEDIA_ROOT_NAMES = ("approved_media", "quarantine_media", "legacy_media")
ALL_ROOT_NAMES = (*MEDIA_ROOT_NAMES, "avatars")


def _quote_identifier(value: str) -> str:
    """Quote a known SQLite identifier."""
    return '"' + value.replace('"', '""') + '"'


def _sha256_file(path: Path) -> tuple[int, str]:
    digest = hashlib.sha256()
    size = 0
    with path.open("rb") as source:
        while chunk := source.read(1024 * 1024):
            size += len(chunk)
            digest.update(chunk)
    return size, digest.hexdigest()




def _detect_mime(path: Path) -> tuple[str, str] | None:
    """Mirror the Python upload route's signature checks for migration files."""
    with path.open("rb") as source:
        header = source.read(64)
    if header.startswith(b"\xff\xd8\xff"):
        return ("image/jpeg", ".jpg")
    if header.startswith(b"\x89PNG\r\n\x1a\n"):
        return ("image/png", ".png")
    if header.startswith(b"RIFF") and header[8:12] == b"WEBP":
        return ("image/webp", ".webp")
    if header.startswith(b"RIFF") and header[8:12] == b"WAVE":
        return ("audio/wav", ".wav")
    if header.startswith(b"OggS"):
        return ("audio/ogg", ".ogg")
    if header.startswith(b"fLaC"):
        return ("audio/flac", ".flac")
    if header.startswith(b"\x1a\x45\xdf\xa3"):
        return ("video/webm", ".webm")
    if header.startswith(b"ID3") or (
        len(header) >= 2 and header[0] == 0xFF
        and (header[1] & 0xE0) == 0xE0 and (header[1] & 0x06) != 0
    ):
        return ("audio/mpeg", ".mp3")
    if len(header) >= 12 and header[4:8] == b"ftyp":
        brand = header[8:12]
        if brand in {b"M4A ", b"M4B ", b"mp4a"}:
            return ("audio/mp4", ".m4a")
        if brand == b"qt  ":
            return ("video/quicktime", ".mov")
        return ("video/mp4", ".mp4")
    if len(header) >= 2 and header[0] == 0xFF and (header[1] & 0xF6) == 0xF0:
        return ("audio/aac", ".aac")
    return None

def _stored_name(legacy_filename: str) -> str:
    """Match the versioned contract's deterministic Python media filename."""
    suffix = Path(legacy_filename).suffix.removeprefix(".").lower()
    if suffix not in TARGET_EXTENSIONS:
        raise ValueError("Legacy extension is not supported by the Python media route.")
    digest = hashlib.sha256(legacy_filename.encode("utf-8")).hexdigest()[:32]
    return f"{digest}.{suffix.lower()}"


def _url_filename(value: Any) -> str | None:
    if value is None or value == "":
        return None
    if not isinstance(value, str):
        raise ValueError("A media URL is not text.")
    path = unquote(urlsplit(value).path)
    if not path:
        raise ValueError("A non-empty media URL has no path.")
    filename = path.rsplit("/", 1)[-1]
    if not filename or filename in {".", ".."} or "\\" in filename:
        raise ValueError("A media URL does not contain a safe filename.")
    return filename


def _table_columns(connection: sqlite3.Connection, table: str) -> set[str]:
    return {
        str(row["name"])
        for row in connection.execute(
            f"PRAGMA table_xinfo({_quote_identifier(table)})"
        )
    }


def _file_index(
    roots: dict[str, Path],
    errors: list[dict[str, str]],
) -> dict[str, dict[str, list[Path]]]:
    index: dict[str, dict[str, list[Path]]] = {}
    for label, root in roots.items():
        if not root.is_dir():
            errors.append(
                {"code": "media_root_missing", "detail": f"Configured root is not a directory: {label}"}
            )
            index[label] = {}
            continue

        by_name: dict[str, list[Path]] = {}
        for path in root.rglob("*"):
            if path.is_symlink():
                errors.append(
                    {"code": "media_symlink_rejected", "detail": f"Symlink found under root: {label}"}
                )
                continue
            if not path.is_file():
                continue
            try:
                path.resolve(strict=True).relative_to(root.resolve(strict=True))
            except (OSError, ValueError):
                errors.append(
                    {"code": "media_path_escape", "detail": f"File escapes configured root: {label}"}
                )
                continue
            by_name.setdefault(path.name, []).append(path)
        index[label] = by_name
    return index


def _find_unique_file(
    filename: str,
    root_labels: tuple[str, ...],
    index: dict[str, dict[str, list[Path]]],
    errors: list[dict[str, str]],
    *,
    kind: str,
) -> tuple[str, Path] | None:
    matches = [
        (label, path)
        for label in root_labels
        for path in index.get(label, {}).get(filename, [])
    ]
    if len(matches) != 1:
        code = "source_file_missing" if not matches else "source_file_ambiguous"
        errors.append(
            {"code": code, "detail": f"{kind} {filename!r} matched {len(matches)} physical files."}
        )
        return None
    return matches[0]


def build_media_preflight(
    database_path: str | Path,
    *,
    media_roots: dict[str, str | Path],
) -> dict[str, Any]:
    """Check SQLite media references against read-only physical file copies."""
    source = Path(database_path).expanduser().resolve(strict=True)
    if not source.is_file():
        raise ValueError("The SQLite snapshot path must refer to a file.")

    unknown_roots = set(media_roots) - set(ALL_ROOT_NAMES)
    if unknown_roots:
        raise ValueError(f"Unknown media root labels: {sorted(unknown_roots)}")
    if not set(media_roots) & set(MEDIA_ROOT_NAMES):
        raise ValueError("At least one approved, quarantine or legacy media root is required.")

    roots = {
        label: Path(value).expanduser().resolve()
        for label, value in media_roots.items()
    }
    connection = sqlite3.connect(f"{source.as_uri()}?mode=ro", uri=True)
    connection.row_factory = sqlite3.Row
    errors: list[dict[str, str]] = []

    try:
        connection.execute("PRAGMA query_only = ON")
        connection.execute("PRAGMA busy_timeout = 5000")

        required_columns = {
            "media_moderation_assets": {"filename", "sha256", "status", "mime"},
            "memories": {"media_url"},
            "users": {"id", "avatar_url"},
        }
        for table, required in required_columns.items():
            actual = _table_columns(connection, table)
            missing = sorted(required - actual)
            if missing:
                raise ValueError(f"SQLite snapshot is missing {table} columns: {missing}")

        index = _file_index(roots, errors)
        media_rows = connection.execute(
            """
            SELECT filename, sha256, status, mime
            FROM media_moderation_assets
            ORDER BY filename
            """
        ).fetchall()
        media_map: dict[str, dict[str, Any]] = {}
        files: list[dict[str, Any]] = []
        target_names: dict[str, str] = {}
        verified_source_locations: set[tuple[str, str]] = set()

        for row in media_rows:
            filename = row["filename"]
            if not isinstance(filename, str) or not filename:
                errors.append(
                    {"code": "invalid_media_filename", "detail": "A media row has no filename."}
                )
                continue
            if filename in media_map:
                errors.append(
                    {"code": "duplicate_media_filename", "detail": f"Duplicate media row: {filename!r}."}
                )
                continue
            if Path(filename).name != filename or "/" in filename or "\\" in filename:
                errors.append(
                    {"code": "unsafe_media_filename", "detail": f"Unsafe legacy media filename: {filename!r}."}
                )
                continue

            status = str(row["status"] or "").strip().lower()
            if status == "review":
                target_status = "pending"
                expected_roots = ("quarantine_media",)
            elif status == "pending":
                target_status = "pending"
                expected_roots = ("quarantine_media",)
            elif status == "rejected":
                target_status = "rejected"
                expected_roots = ("quarantine_media",)
            elif status == "approved":
                target_status = "approved"
                expected_roots = ("approved_media", "legacy_media")
            else:
                errors.append(
                    {"code": "unsupported_media_status", "detail": f"Unsupported status for {filename!r}."}
                )
                continue

            expected_hash = row["sha256"]
            if not isinstance(expected_hash, str) or not SHA256_RE.fullmatch(expected_hash):
                errors.append(
                    {"code": "invalid_source_sha256", "detail": f"Invalid source SHA-256 for {filename!r}."}
                )
                continue

            match = _find_unique_file(
                filename, expected_roots, index, errors, kind="Media file"
            )
            if match is None:
                continue
            root_label, path = match
            try:
                byte_size, actual_hash = _sha256_file(path)
            except OSError as error:
                errors.append(
                    {"code": "media_file_unreadable", "detail": f"{filename!r}: {error}"}
                )
                continue

            if actual_hash != expected_hash:
                errors.append(
                    {"code": "media_sha256_mismatch", "detail": f"Physical hash differs for {filename!r}."}
                )
                continue
            try:
                stored_name = _stored_name(filename)
            except ValueError as error:
                errors.append(
                    {"code": "unsupported_target_media_extension", "detail": f"{filename!r}: {error}"}
                )
                continue
            try:
                detected = _detect_mime(path)
            except OSError as error:
                errors.append({"code": "media_file_unreadable", "detail": f"{filename!r}: {error}"})
                continue
            source_mime = row["mime"]
            if detected is None:
                errors.append({"code": "media_signature_unsupported", "detail": f"Could not identify file content for {filename!r}."})
                continue
            if detected[1] != Path(filename).suffix.lower():
                errors.append({"code": "media_extension_signature_mismatch", "detail": f"File extension does not match detected content for {filename!r}."})
                continue
            if detected[0] != source_mime:
                errors.append({"code": "media_mime_signature_mismatch", "detail": f"Legacy MIME does not match detected content for {filename!r}."})
                continue
            previous = target_names.get(stored_name)
            if previous is not None and previous != filename:
                errors.append(
                    {"code": "target_filename_collision", "detail": f"{previous!r} and {filename!r} map to one target name."}
                )
                continue
            target_names[stored_name] = filename
            verified_source_locations.add((root_label, filename))
            media_map[filename] = {
                "stored_name": stored_name,
                "status": target_status,
                "mime_type": detected[0],
            }
            files.append(
                {
                    "kind": "media",
                    "legacy_filename": filename,
                    "source_root": root_label,
                    "stored_name": stored_name,
                    "status": target_status,
                    "mime_type": detected[0],
                    "byte_size": byte_size,
                    "sha256": actual_hash,
                    "checksum_verified": True,
                }
            )

        memory_rows = connection.execute(
            "SELECT media_url FROM memories WHERE media_url IS NOT NULL AND media_url != ''"
        ).fetchall()
        memory_refs_resolved = 0
        for row in memory_rows:
            try:
                filename = _url_filename(row["media_url"])
            except ValueError as error:
                errors.append({"code": "invalid_memory_media_url", "detail": str(error)})
                continue
            if filename not in media_map:
                errors.append(
                    {"code": "memory_media_unmapped", "detail": f"Memory media reference has no verified media row: {filename!r}."}
                )
                continue
            if media_map[filename]["status"] != "approved":
                errors.append(
                    {"code": "memory_media_not_approved", "detail": f"Memory media reference is not approved for normal delivery: {filename!r}."}
                )
                continue
            memory_refs_resolved += 1

        avatar_rows = connection.execute(
            "SELECT id, avatar_url FROM users WHERE avatar_url IS NOT NULL AND avatar_url != '' ORDER BY id"
        ).fetchall()
        avatar_count = 0
        for row in avatar_rows:
            try:
                filename = _url_filename(row["avatar_url"])
            except ValueError as error:
                errors.append({"code": "invalid_avatar_url", "detail": str(error)})
                continue
            if filename is None:
                continue
            owner_match = AVATAR_OWNER_RE.match(filename)
            if owner_match is None or int(owner_match.group(1)) != int(row["id"]):
                errors.append(
                    {"code": "avatar_owner_mismatch", "detail": f"Avatar filename does not encode user {row['id']}."}
                )
                continue
            match = _find_unique_file(
                filename, ("avatars",), index, errors, kind="Avatar file"
            )
            if match is None:
                continue
            root_label, path = match
            try:
                byte_size, actual_hash = _sha256_file(path)
            except OSError as error:
                errors.append(
                    {"code": "avatar_file_unreadable", "detail": f"Avatar for user {row['id']}: {error}"}
                )
                continue
            try:
                stored_name = _stored_name(filename)
            except ValueError as error:
                errors.append(
                    {"code": "unsupported_target_avatar_extension", "detail": f"Avatar for user {row['id']}: {error}"}
                )
                continue
            try:
                detected = _detect_mime(path)
            except OSError as error:
                errors.append({"code": "avatar_file_unreadable", "detail": f"Avatar for user {row['id']}: {error}"})
                continue
            if detected is None or detected[0] not in {"image/jpeg", "image/png", "image/webp"}:
                errors.append({"code": "avatar_signature_unsupported", "detail": f"Avatar content type is unsupported for user {row['id']}."})
                continue
            if detected[1] != Path(filename).suffix.lower():
                errors.append({"code": "avatar_extension_signature_mismatch", "detail": f"Avatar extension does not match content for user {row['id']}."})
                continue
            previous = target_names.get(stored_name)
            if previous is not None and previous != filename:
                errors.append(
                    {"code": "target_filename_collision", "detail": f"{previous!r} and avatar {filename!r} map to one target name."}
                )
                continue
            target_names[stored_name] = filename
            verified_source_locations.add((root_label, filename))
            files.append(
                {
                    "kind": "avatar",
                    "user_id": int(row["id"]),
                    "legacy_filename": filename,
                    "source_root": root_label,
                    "stored_name": stored_name,
                    "status": "approved",
                    "mime_type": detected[0],
                    "byte_size": byte_size,
                    "sha256": actual_hash,
                    "checksum_computed": True,
                }
            )
            avatar_count += 1

        orphaned_files: list[dict[str, str]] = []
        for root_label, named_files in index.items():
            for filename, paths in named_files.items():
                if (root_label, filename) in verified_source_locations:
                    continue
                for _path in paths:
                    orphaned_files.append(
                        {"source_root": root_label, "legacy_filename": filename}
                    )
                    errors.append(
                        {"code": "unmatched_physical_file", "detail": f"Unmatched source file {filename!r} in {root_label}."}
                    )

        return {
            "format": FORMAT,
            "database_input": "declared_offline_sqlite_snapshot",
            "database_open_mode": "read_only_query_only",
            "media_roots_scanned": sorted(roots),
            "physical_files_scanned": sum(
                len(paths) for named_files in index.values() for paths in named_files.values()
            ),
            "unmatched_physical_file_count": len(orphaned_files),
            "unmatched_physical_files": orphaned_files,
            "source_media_rows": len(media_rows),
            "verified_media_files": sum(item["kind"] == "media" for item in files),
            "nonempty_memory_media_references": len(memory_rows),
            "verified_memory_media_references": memory_refs_resolved,
            "nonempty_avatar_references": len(avatar_rows),
            "verified_avatar_files": avatar_count,
            "planned_files": files,
            "errors": errors,
            "preflight_passed": not errors
            and len(media_map) == len(media_rows)
            and memory_refs_resolved == len(memory_rows)
            and avatar_count == len(avatar_rows),
            "database_modified": False,
            "media_copied_or_renamed": False,
            "postgresql_connected": False,
            "records_imported": False,
            "rehearsal_ready": False,
        }
    finally:
        connection.close()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description=(
            "Read-only reconciliation of SQLite media/avatar rows and physical "
            "files. Use only an offline, transactionally consistent backup."
        )
    )
    parser.add_argument("database", help="Path to an offline SQLite backup, never the live DB.")
    parser.add_argument(
        "--acknowledge-offline-backup",
        action="store_true",
        help="Confirm that the input is an offline, transactionally consistent backup.",
    )
    for label in ALL_ROOT_NAMES:
        parser.add_argument(f"--{label.replace('_', '-')}-root", dest=f"{label}_root")
    parser.add_argument("--output", help="Optional JSON report destination.")
    args = parser.parse_args(argv)

    if not args.acknowledge_offline_backup:
        print("Refusing to inspect a database not explicitly identified as an offline backup.", file=sys.stderr)
        return 2

    media_roots = {
        label: getattr(args, f"{label}_root")
        for label in ALL_ROOT_NAMES
        if getattr(args, f"{label}_root")
    }
    source = Path(args.database).expanduser().resolve()
    target = Path(args.output).expanduser().resolve() if args.output else None
    if target is not None:
        if target == source or any(
            target == root or root in target.parents
            for root in (Path(value).expanduser().resolve() for value in media_roots.values())
        ):
            print("Report output must not overwrite the database or source media.", file=sys.stderr)
            return 2

    try:
        report = build_media_preflight(source, media_roots=media_roots)
    except (OSError, sqlite3.Error, ValueError) as error:
        print(f"SQLite media preflight failed: {error}", file=sys.stderr)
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
