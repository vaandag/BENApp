"""Pure, deterministic PHP/SQLite row transformations for BENApp migration rehearsal.

No database connections, file I/O, network calls or target writes are performed
here. The importer must provide verified media evidence and call these
transformers before staging rows in a separate PostgreSQL transaction.
"""

from __future__ import annotations

import hashlib
import json
import math
import re
from datetime import UTC, datetime
from decimal import Decimal, InvalidOperation
from pathlib import PurePosixPath
from typing import Any, Mapping
from urllib.parse import unquote, urlsplit

from sqlalchemy import BigInteger, Boolean, DateTime, Float, Integer, JSON, Numeric, String, Text

from app.models import Base

SHA256_RE = re.compile(r"^[a-f0-9]{64}$")
MEDIA_ROUTE_PREFIX = "/api/media/"


class RowTransformError(ValueError):
    """A source row cannot be transformed without guessing or losing data."""


def _legacy_filename(value: Any, *, field: str) -> str | None:
    if value is None or value == "":
        return None
    if not isinstance(value, str):
        raise RowTransformError(f"{field} must be text.")
    path = unquote(urlsplit(value).path)
    filename = path.rsplit("/", 1)[-1] if path else ""
    if (
        not filename
        or filename in {".", ".."}
        or "/" in filename
        or "\\" in filename
        or "\x00" in filename
    ):
        raise RowTransformError(f"{field} does not contain a safe legacy filename.")
    return filename


def deterministic_upload_id(filename: str) -> str:
    if not filename or PurePosixPath(filename).name != filename or "\\" in filename:
        raise RowTransformError("A safe legacy filename is required for upload_id.")
    digest = hashlib.sha256(filename.encode("utf-8")).hexdigest()[:32]
    return f"legacy-{digest}"


def _normalise_datetime(value: Any, *, field: str) -> datetime | None:
    if value is None:
        return None
    if isinstance(value, datetime):
        parsed = value
    elif isinstance(value, str) and value.strip():
        try:
            parsed = datetime.fromisoformat(value.strip().replace("Z", "+00:00"))
        except ValueError as error:
            raise RowTransformError(f"{field} is not a supported ISO-8601 timestamp.") from error
    else:
        raise RowTransformError(f"{field} must be an ISO-8601 timestamp or NULL.")
    if parsed.tzinfo is None or parsed.utcoffset() is None:
        raise RowTransformError(f"{field} has no timezone; migration cannot guess one.")
    return parsed.astimezone(UTC)


def _target_value(value: Any, column_type: Any, *, field: str) -> Any:
    if value is None:
        return None
    if isinstance(column_type, DateTime):
        return _normalise_datetime(value, field=field)
    if isinstance(column_type, Boolean):
        if isinstance(value, bool):
            return value
        if isinstance(value, int) and value in (0, 1):
            return bool(value)
        raise RowTransformError(f"{field} is not an unambiguous SQLite boolean.")
    if isinstance(column_type, (BigInteger, Integer)):
        if isinstance(value, bool):
            raise RowTransformError(f"{field} is not an integer.")
        if isinstance(value, int):
            number = value
        elif isinstance(value, float) and math.isfinite(value) and value.is_integer():
            number = int(value)
        elif isinstance(value, Decimal) and value.is_finite() and value == value.to_integral_value():
            number = int(value)
        else:
            raise RowTransformError(f"{field} is not an integer.")
        minimum, maximum = (
            (-(2**63), 2**63 - 1)
            if isinstance(column_type, BigInteger)
            else (-(2**31), 2**31 - 1)
        )
        if not minimum <= number <= maximum:
            raise RowTransformError(f"{field} is outside the target integer range.")
        return number
    if isinstance(column_type, Float):
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            raise RowTransformError(f"{field} is not numeric.")
        number = float(value)
        if not math.isfinite(number):
            raise RowTransformError(f"{field} is not a finite number.")
        return number
    if isinstance(column_type, Numeric):
        try:
            number = Decimal(str(value))
        except (InvalidOperation, ValueError) as error:
            raise RowTransformError(f"{field} is not a valid decimal.") from error
        if not number.is_finite():
            raise RowTransformError(f"{field} is not a finite decimal.")
        return number
    if isinstance(column_type, JSON):
        if isinstance(value, str):
            try:
                return json.loads(value)
            except json.JSONDecodeError as error:
                raise RowTransformError(f"{field} contains invalid JSON.") from error
        return value
    if isinstance(column_type, (String, Text)):
        if not isinstance(value, str):
            if isinstance(value, bool) or not isinstance(value, (int, float, Decimal)):
                raise RowTransformError(f"{field} must be text.")
            if isinstance(value, float) and not math.isfinite(value):
                raise RowTransformError(f"{field} cannot be stringified without loss.")
            if isinstance(value, Decimal) and not value.is_finite():
                raise RowTransformError(f"{field} cannot be stringified without loss.")
            value = str(value)
        maximum = getattr(column_type, "length", None)
        if maximum and len(value) > maximum:
            raise RowTransformError(f"{field} exceeds target length {maximum}.")
        return value
    return value


def _stored_name(filename: str) -> str:
    extension = PurePosixPath(filename).suffix.removeprefix(".").lower()
    allowed = {"jpg", "png", "webp", "mp4", "mov", "webm", "mp3", "m4a", "aac", "wav", "ogg", "flac"}
    if extension not in allowed:
        raise RowTransformError("Legacy media filename has an unsupported extension.")
    digest = hashlib.sha256(filename.encode("utf-8")).hexdigest()[:32]
    return f"{digest}.{extension}"


def _media_context(media_report: Mapping[str, Any]) -> tuple[dict[str, dict[str, Any]], dict[tuple[int, str], dict[str, Any]]]:
    if media_report.get("format") != "benapp-sqlite-media-preflight/v1":
        raise RowTransformError("A supported physical media preflight report is required.")
    if media_report.get("preflight_passed") is not True:
        raise RowTransformError("Physical media preflight did not pass.")
    media: dict[str, dict[str, Any]] = {}
    avatars: dict[tuple[int, str], dict[str, Any]] = {}
    for item in media_report.get("planned_files", []):
        if not isinstance(item, Mapping):
            raise RowTransformError("Media preflight contains an invalid file entry.")
        filename = item.get("legacy_filename")
        if not isinstance(filename, str) or not filename:
            raise RowTransformError("Media preflight contains a file without a legacy filename.")
        if item.get("kind") == "media":
            if item.get("checksum_verified") is not True:
                raise RowTransformError(f"Media file {filename!r} has no verified checksum.")
            if item.get("sha256") is None or not SHA256_RE.fullmatch(str(item.get("sha256"))):
                raise RowTransformError(f"Media file {filename!r} has an invalid checksum.")
            if not isinstance(item.get("byte_size"), int) or item.get("byte_size") < 0:
                raise RowTransformError(f"Media file {filename!r} has an invalid byte size.")
            if not isinstance(item.get("mime_type"), str) or not item.get("mime_type"):
                raise RowTransformError(f"Media file {filename!r} has no verified MIME type.")
            if item.get("stored_name") != _stored_name(filename):
                raise RowTransformError(f"Media file {filename!r} has an unexpected target filename.")
            if filename in media:
                raise RowTransformError(f"Duplicate media evidence for {filename!r}.")
            media[filename] = dict(item)
        elif item.get("kind") == "avatar":
            owner = item.get("user_id")
            if not isinstance(owner, int) or item.get("checksum_computed") is not True:
                raise RowTransformError(f"Avatar evidence for {filename!r} is incomplete.")
            if item.get("sha256") is None or not SHA256_RE.fullmatch(str(item.get("sha256"))):
                raise RowTransformError(f"Avatar {filename!r} has an invalid checksum.")
            if not isinstance(item.get("byte_size"), int) or item.get("byte_size") < 0:
                raise RowTransformError(f"Avatar {filename!r} has an invalid byte size.")
            if item.get("mime_type") not in {"image/jpeg", "image/png", "image/webp"}:
                raise RowTransformError(f"Avatar {filename!r} has an unsupported MIME type.")
            if item.get("status") != "approved":
                raise RowTransformError(f"Avatar {filename!r} is not approved for normal delivery.")
            if item.get("stored_name") != _stored_name(filename):
                raise RowTransformError(f"Avatar {filename!r} has an unexpected target filename.")
            key = (owner, filename)
            if key in avatars:
                raise RowTransformError(f"Duplicate avatar evidence for {filename!r}.")
            avatars[key] = dict(item)
        else:
            raise RowTransformError("Media preflight contains an unknown file kind.")
    return media, avatars


def _categories(value: Any) -> dict[str, bool]:
    try:
        parsed = json.loads(value) if isinstance(value, str) else value
    except (TypeError, json.JSONDecodeError) as error:
        raise RowTransformError("Legacy moderation categories contain invalid JSON.") from error
    if not isinstance(parsed, list) or any(
        not isinstance(name, str) or not name.strip() for name in parsed
    ):
        raise RowTransformError("Legacy moderation categories must be an array of non-empty strings.")
    return {name: True for name in sorted(set(parsed))}


def _rewrite_media_url(
    value: Any,
    *,
    field: str,
    media: Mapping[str, dict[str, Any]],
    avatar: Mapping[tuple[int, str], dict[str, Any]] | None = None,
    owner_id: int | None = None,
) -> str:
    if value is None or value == "":
        return ""
    filename = _legacy_filename(value, field=field)
    plan = media.get(filename)
    if plan is None and avatar is not None and owner_id is not None:
        plan = avatar.get((owner_id, filename))
    if plan is None:
        raise RowTransformError(f"{field} references a file without verified physical evidence.")
    if plan.get("status") != "approved":
        raise RowTransformError(f"{field} references media that is not approved for normal delivery.")
    stored_name = plan.get("stored_name")
    if not isinstance(stored_name, str) or not re.fullmatch(
        r"[a-f0-9]{32}\.(jpg|png|webp|mp4|mov|webm|mp3|m4a|aac|wav|ogg|flac)",
        stored_name,
    ):
        raise RowTransformError(f"{field} has an invalid deterministic target media name.")
    return MEDIA_ROUTE_PREFIX + stored_name


def transform_media_asset_row(
    source_row: Mapping[str, Any],
    *,
    media_report: Mapping[str, Any],
    media_context: tuple[
        dict[str, dict[str, Any]], dict[tuple[int, str], dict[str, Any]]
    ] | None = None,
) -> dict[str, Any]:
    """Transform one verified media_moderation_assets row to MediaAsset columns."""
    media, _ = media_context if media_context is not None else _media_context(media_report)
    filename = source_row.get("filename")
    if not isinstance(filename, str) or not filename:
        raise RowTransformError("Legacy media row has no filename.")
    plan = media.get(filename)
    if plan is None:
        raise RowTransformError("Legacy media row has no verified physical-file plan.")
    if plan.get("sha256") != source_row.get("sha256"):
        raise RowTransformError("Physical media checksum evidence differs from the source row.")
    expected_status = {
        "review": "pending",
        "pending": "pending",
        "approved": "approved",
        "rejected": "rejected",
    }.get(str(source_row.get("status") or "").strip().lower())
    if expected_status is None or plan.get("status") != expected_status:
        raise RowTransformError("Legacy media status differs from its verified file plan.")
    mime_type = source_row.get("mime")
    if not isinstance(mime_type, str) or not mime_type:
        raise RowTransformError("Legacy media row has no MIME type.")
    if plan.get("mime_type") != mime_type:
        raise RowTransformError("Verified physical MIME type differs from the legacy media row.")

    status = expected_status
    moderated_at = source_row.get("moderated_at")
    result = {
        "owner_id": source_row.get("user_id"),
        "upload_id": deterministic_upload_id(filename),
        "stored_name": plan["stored_name"],
        "original_name": filename[:255],
        "mime_type": mime_type,
        "byte_size": plan.get("byte_size"),
        "sha256": source_row.get("sha256"),
        "status": status,
        "created_at": source_row.get("created_at"),
        "approved_at": moderated_at if status == "approved" else None,
        "reviewed_by": source_row.get("reviewed_by"),
        "reviewed_at": source_row.get("reviewed_at"),
        "moderation_provider": source_row.get("provider") or "manual-review",
        "moderation_flagged": (
            False if status == "approved" else True if status == "rejected" else None
        ),
        "moderation_categories": _categories(source_row.get("categories", "[]")),
        "moderation_checked_at": moderated_at,
        "moderation_error": "",
    }
    return _coerce_target_row("media_assets", result)


def transform_avatar_media_asset_row(
    user_row: Mapping[str, Any],
    *,
    media_report: Mapping[str, Any],
    media_context: tuple[
        dict[str, dict[str, Any]], dict[tuple[int, str], dict[str, Any]]
    ] | None = None,
) -> dict[str, Any] | None:
    """Create the approved MediaAsset row required by a verified legacy avatar."""
    _, avatars = media_context if media_context is not None else _media_context(media_report)
    filename = _legacy_filename(user_row.get("avatar_url"), field="users.avatar_url")
    if filename is None:
        return None
    owner_id = user_row.get("id")
    if not isinstance(owner_id, int):
        raise RowTransformError("Avatar owner id must be an integer.")
    plan = avatars.get((owner_id, filename))
    if plan is None:
        raise RowTransformError("Avatar has no matching verified physical-file evidence.")
    mime_type = plan.get("mime_type")
    if mime_type not in {"image/jpeg", "image/png", "image/webp"}:
        raise RowTransformError("Verified legacy avatar MIME type is unsupported.")
    result = {
        "owner_id": owner_id,
        "upload_id": deterministic_upload_id(filename),
        "stored_name": plan.get("stored_name"),
        "original_name": filename[:255],
        "mime_type": mime_type,
        "byte_size": plan.get("byte_size"),
        "sha256": plan.get("sha256"),
        "status": "approved",
        "moderation_provider": "legacy-avatar-upload",
        "moderation_flagged": False,
        "moderation_categories": {},
        "moderation_error": "",
    }
    return _coerce_target_row("media_assets", result)


def _coerce_target_row(target_table: str, values: Mapping[str, Any]) -> dict[str, Any]:
    target = Base.metadata.tables.get(target_table)
    if target is None:
        raise RowTransformError(f"Target ORM table is not registered: {target_table}.")
    output: dict[str, Any] = {}
    for name, value in values.items():
        column = target.columns.get(name)
        if column is None:
            raise RowTransformError(f"Transformed field has no target column: {target_table}.{name}.")
        if value is None and not column.nullable:
            raise RowTransformError(f"Required target field is NULL: {target_table}.{name}.")
        output[name] = _target_value(value, column.type, field=f"{target_table}.{name}")
    return output


def transform_source_row(
    source_table: str,
    source_row: Mapping[str, Any],
    *,
    contract: Mapping[str, Any],
    media_report: Mapping[str, Any],
    media_context: tuple[
        dict[str, dict[str, Any]], dict[tuple[int, str], dict[str, Any]]
    ] | None = None,
) -> tuple[str, dict[str, Any]]:
    """Return (target_table, transformed_values) for one source data row.

    All target datetime values are normalized to UTC only when the source
    timestamp is explicitly timezone-aware. Numeric source IDs are preserved.
    """
    mappings = [
        item for item in contract.get("mappings", [])
        if item.get("source") == source_table
    ]
    if len(mappings) != 1:
        raise RowTransformError(f"Source table has no unique import mapping: {source_table}.")
    mapping = mappings[0]
    target_table = mapping["target"]

    context = media_context if media_context is not None else _media_context(media_report)
    if source_table == "media_moderation_assets":
        return target_table, transform_media_asset_row(
            source_row, media_report=media_report, media_context=context
        )

    media, avatars = context
    renames = contract.get("column_renames", {}).get(source_table, {})
    target = Base.metadata.tables.get(target_table)
    if target is None:
        raise RowTransformError(f"Target ORM table is not registered: {target_table}.")

    values: dict[str, Any] = {}
    for source_name, raw_value in source_row.items():
        target_name = renames.get(source_name, source_name)
        if target_name not in target.columns:
            raise RowTransformError(
                f"Unmapped source column: {source_table}.{source_name} -> {target_table}.{target_name}."
            )
        value = raw_value
        if source_table == "sessions" and source_name == "token":
            if not isinstance(value, str) or not value:
                raise RowTransformError("A legacy session token must be non-empty UTF-8 text.")
            try:
                raw_token = value.encode("utf-8", errors="strict")
            except UnicodeEncodeError as error:
                raise RowTransformError("A legacy session token is not valid UTF-8.") from error
            if not SHA256_RE.fullmatch(value):
                value = hashlib.sha256(raw_token).hexdigest()
        elif source_table == "memories" and source_name == "media_url":
            value = _rewrite_media_url(value, field="memories.media_url", media=media)
        elif source_table == "users" and source_name == "avatar_url":
            value = _rewrite_media_url(
                value,
                field="users.avatar_url",
                media=media,
                avatar=avatars,
                owner_id=source_row.get("id"),
            )
        elif source_table == "lives" and source_name == "place" and value is None:
            value = ""
        values[target_name] = value

    if source_table == "users":
        values["updated_at"] = source_row.get("created_at")
    elif source_table == "comments":
        values["created_at"] = source_row.get("updated_at")

    return target_table, _coerce_target_row(target_table, values)
