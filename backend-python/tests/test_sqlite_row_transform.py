from __future__ import annotations

import hashlib
from pathlib import PurePosixPath
from datetime import UTC, datetime

import pytest

from scripts.sqlite_import_preflight import load_contract
from scripts.sqlite_row_transform import (
    RowTransformError,
    deterministic_upload_id,
    transform_avatar_media_asset_row,
    transform_media_asset_row,
    transform_source_row,
)


APPROVED_FILENAME = "u_7_photo-a.jpg"
PENDING_FILENAME = "u_8_clip-b.mp4"
AVATAR_FILENAME = "u_7_avatar-c.png"
APPROVED_HASH = hashlib.sha256(b"approved content").hexdigest()
PENDING_HASH = hashlib.sha256(b"pending content").hexdigest()
AVATAR_HASH = hashlib.sha256(b"avatar content").hexdigest()


def _target_name(filename: str) -> str:
    digest = hashlib.sha256(filename.encode("utf-8")).hexdigest()[:32]
    extension = PurePosixPath(filename).suffix.lower()
    return f"{digest}{extension}"


@pytest.fixture
def contract() -> dict:
    return load_contract()


@pytest.fixture
def media_report() -> dict:
    return {
        "format": "benapp-sqlite-media-preflight/v1",
        "preflight_passed": True,
        "planned_files": [
            {
                "kind": "media",
                "legacy_filename": APPROVED_FILENAME,
                "stored_name": _target_name(APPROVED_FILENAME),
                "status": "approved",
                "byte_size": 16,
                "sha256": APPROVED_HASH,
                "mime_type": "image/jpeg",
                "checksum_verified": True,
            },
            {
                "kind": "media",
                "legacy_filename": PENDING_FILENAME,
                "stored_name": _target_name(PENDING_FILENAME),
                "status": "pending",
                "byte_size": 15,
                "sha256": PENDING_HASH,
                "mime_type": "video/mp4",
                "checksum_verified": True,
            },
            {
                "kind": "avatar",
                "user_id": 7,
                "legacy_filename": AVATAR_FILENAME,
                "stored_name": _target_name(AVATAR_FILENAME),
                "status": "approved",
                "byte_size": 14,
                "sha256": AVATAR_HASH,
                "mime_type": "image/png",
                "checksum_computed": True,
            },
        ],
    }


def test_session_token_preserves_sha256_and_hashes_exact_legacy_bytes(
    contract: dict, media_report: dict
) -> None:
    legacy = "Legacy Bearer Token / Case-Sensitive"
    target, row = transform_source_row(
        "sessions",
        {
            "token": legacy,
            "user_id": 7,
            "expires_at": "2026-12-25T10:00:00+03:00",
            "created_at": "2026-12-24T10:00:00Z",
        },
        contract=contract,
        media_report=media_report,
    )
    assert target == "sessions"
    assert row["token"] == hashlib.sha256(legacy.encode("utf-8")).hexdigest()
    assert row["user_id"] == 7
    assert row["expires_at"] == datetime(2026, 12, 25, 7, 0, tzinfo=UTC)

    digest = "d" * 64
    _, preserved = transform_source_row(
        "sessions",
        {
            "token": digest,
            "user_id": 7,
            "expires_at": "2026-12-25T10:00:00+00:00",
            "created_at": "2026-12-24T10:00:00+00:00",
        },
        contract=contract,
        media_report=media_report,
    )
    assert preserved["token"] == digest


def test_user_and_memory_media_urls_are_rewritten_only_from_verified_context(
    contract: dict, media_report: dict
) -> None:
    _, user = transform_source_row(
        "users",
        {
            "id": 7,
            "username": "bican",
            "email": "user@example.test",
            "password_hash": "legacy-hash-preserved",
            "xp": 10,
            "coins": 20,
            "bio": "",
            "avatar_url": f"https://legacy.example/uploads/avatars/{AVATAR_FILENAME}",
            "bio_font": "default",
            "bio_color": 12307199,
            "created_at": "2026-12-24T10:00:00+03:00",
        },
        contract=contract,
        media_report=media_report,
    )
    assert user["id"] == 7
    assert user["password_hash"] == "legacy-hash-preserved"
    assert user["avatar_url"] == "/api/media/" + _target_name(AVATAR_FILENAME)
    assert user["updated_at"] == datetime(2026, 12, 24, 7, 0, tzinfo=UTC)

    _, memory = transform_source_row(
        "memories",
        {
            "id": 101,
            "user_id": 7,
            "title": "old memory",
            "body": "",
            "lat": 41.0,
            "lng": 29.0,
            "location_accuracy": None,
            "location_captured_at": None,
            "media_type": "image",
            "privacy": "public",
            "post_type": "memory",
            "expires_at": None,
            "media_url": f"/uploads/media/{APPROVED_FILENAME}",
            "tags": "[]",
            "text_card_style": "paper",
            "entry_format": "post",
            "created_at": "2026-12-24T10:00:00+00:00",
        },
        contract=contract,
        media_report=media_report,
    )
    assert memory["id"] == 101
    assert memory["media_url"] == "/api/media/" + _target_name(APPROVED_FILENAME)


def test_comments_and_live_place_legacy_column_policies(
    contract: dict, media_report: dict
) -> None:
    _, comment = transform_source_row(
        "comments",
        {
            "id": 9,
            "memory_id": 101,
            "user_id": 7,
            "parent_comment_id": None,
            "body": "hello",
            "updated_at": "2026-12-24T10:15:00+03:00",
        },
        contract=contract,
        media_report=media_report,
    )
    assert comment["created_at"] == datetime(2026, 12, 24, 7, 15, tzinfo=UTC)

    _, live = transform_source_row(
        "lives",
        {
            "id": 12,
            "user_id": 7,
            "title": "live",
            "place": None,
            "status": "live",
            "viewers": 0,
            "host_peer_id": None,
            "created_at": "2026-12-24T10:00:00+00:00",
        },
        contract=contract,
        media_report=media_report,
    )
    assert live["id"] == 12
    assert live["place"] == ""


def test_legacy_media_row_is_transformed_without_fabricating_its_id(
    contract: dict, media_report: dict
) -> None:
    row = transform_media_asset_row(
           {
            "filename": APPROVED_FILENAME,
            "user_id": 7,
            "sha256": APPROVED_HASH,
            "mime": "image/jpeg",
            "status": "approved",
            "provider": "legacy-reviewer",
            "categories": '["image","face","image"]',
            "moderated_at": "2026-12-23T10:00:00+03:00",
            "created_at": "2026-12-22T10:00:00+03:00",
            "reviewed_by": 3,
            "reviewed_at": "2026-12-23T10:00:00+03:00",
        },
        media_report=media_report,
    )
    assert row["status"] == "approved"
    assert "id" not in row
    assert row["owner_id"] == 7
    assert row["upload_id"] == deterministic_upload_id(APPROVED_FILENAME)
    assert row["stored_name"] == _target_name(APPROVED_FILENAME)
    assert row["original_name"] == APPROVED_FILENAME
    assert row["byte_size"] == 16
    assert row["status"] == "approved"
    assert row["approved_at"] == datetime(2026, 12, 23, 7, 0, tzinfo=UTC)
    assert row["moderation_checked_at"] == datetime(2026, 12, 23, 7, 0, tzinfo=UTC)
    assert row["moderation_flagged"] is False
    assert row["moderation_categories"] == {"face": True, "image": True}


def test_review_media_maps_to_pending_and_rejected_is_flagged(
    media_report: dict
) -> None:
    pending = {
        "filename": PENDING_FILENAME,
        "user_id": 8,
        "sha256": PENDING_HASH,
        "mime": "video/mp4",
        "status": "review",
        "provider": "",
        "categories": "[]",
        "moderated_at": "2026-12-23T10:00:00+00:00",
        "created_at": "2026-12-22T10:00:00+00:00",
        "reviewed_by": None,
        "reviewed_at": None,
    }
    row = transform_media_asset_row(pending, media_report=media_report)
    assert row["status"] == "pending"
    assert row["approved_at"] is None
    assert row["moderation_flagged"] is None
    assert row["moderation_provider"] == "manual-review"

    rejected = dict(pending, status="rejected", sha256=PENDING_HASH)
    report = dict(media_report)
    report["planned_files"] = [
        dict(item, status="rejected") if item["legacy_filename"] == PENDING_FILENAME else item
        for item in media_report["planned_files"]
    ]
    rejected_row = transform_media_asset_row(rejected, media_report=report)
    assert rejected_row["status"] == "rejected"
    assert rejected_row["moderation_flagged"] is True


def test_avatar_generates_approved_media_asset_and_uses_verified_mime(
    media_report: dict
) -> None:
    row = transform_avatar_media_asset_row(
        {"id": 7, "avatar_url": f"/uploads/avatars/{AVATAR_FILENAME}"},
        media_report=media_report,
    )
    assert row is not None
    assert row["owner_id"] == 7
    assert row["status"] == "approved"
    assert row["mime_type"] == "image/png"
    assert row["byte_size"] == 14
    assert row["moderation_flagged"] is False


def test_transform_fails_closed_for_missing_media_or_ambiguous_timestamp(
    contract: dict, media_report: dict
) -> None:
    with pytest.raises(RowTransformError, match="verified physical evidence"):
        transform_source_row(
            "memories",
            {
                "id": 1,
                "user_id": 7,
                "title": "x",
                "body": "",
                "lat": None,
                "lng": None,
                "location_accuracy": None,
                "location_captured_at": None,
                "media_type": "image",
                "privacy": "public",
                "post_type": "memory",
                "expires_at": None,
                "media_url": "/uploads/media/missing.jpg",
                "tags": "[]",
                "text_card_style": "paper",
                "entry_format": "post",
                "created_at": "2026-12-24T10:00:00+00:00",
            },
            contract=contract,
            media_report=media_report,
        )

    with pytest.raises(RowTransformError, match="has no timezone"):
        transform_source_row(
            "sessions",
            {
                "token": "legacy-token",
                "user_id": 7,
                "expires_at": "2026-12-25 10:00:00",
                "created_at": "2026-12-24T10:00:00+00:00",
            },
            contract=contract,
            media_report=media_report,
        )


def test_media_transform_rejects_hash_status_and_mime_mismatch(
    media_report: dict
) -> None:
    base = {
        "filename": APPROVED_FILENAME,
        "user_id": 7,
        "sha256": APPROVED_HASH,
        "mime": "image/jpeg",
        "status": "approved",
        "provider": "",
        "categories": "[]",
        "moderated_at": "2026-12-23T10:00:00+00:00",
        "created_at": "2026-12-22T10:00:00+00:00",
        "reviewed_by": None,
        "reviewed_at": None,
    }
    for field, value, message in (
        ("sha256", "0" * 64, "checksum"),
        ("status", "rejected", "status"),
        ("mime", "image/png", "MIME"),
    ):
        with pytest.raises(RowTransformError, match=message):
            transform_media_asset_row(dict(base, **{field: value}), media_report=media_report)


def test_category_transform_refuses_non_array_json(media_report: dict) -> None:
    row = {
        "filename": APPROVED_FILENAME,
        "user_id": 7,
        "sha256": APPROVED_HASH,
        "mime": "image/jpeg",
        "status": "approved",
        "provider": "",
        "categories": '{"image":true}',
        "moderated_at": "2026-12-23T10:00:00+00:00",
        "created_at": "2026-12-22T10:00:00+00:00",
        "reviewed_by": None,
        "reviewed_at": None,
    }
    with pytest.raises(RowTransformError, match="array of non-empty strings"):
        transform_media_asset_row(row, media_report=media_report)



def test_memory_url_cannot_be_rewritten_to_pending_or_rejected_media(
    contract: dict, media_report: dict
) -> None:
    pending_media = {
        "id": 102,
        "user_id": 8,
        "title": "pending media",
        "body": "",
        "lat": None,
        "lng": None,
        "location_accuracy": None,
        "location_captured_at": None,
        "media_type": "video",
        "privacy": "public",
        "post_type": "memory",
        "expires_at": None,
        "media_url": f"/uploads/media/{PENDING_FILENAME}",
        "tags": "[]",
        "text_card_style": "paper",
        "entry_format": "post",
        "created_at": "2026-12-24T10:00:00+00:00",
    }
    with pytest.raises(RowTransformError, match="not approved"):
        transform_source_row(
            "memories",
            pending_media,
            contract=contract,
            media_report=media_report,
        )



def test_avatar_transform_rejects_pending_media_evidence(
    media_report: dict,
) -> None:
    pending_report = dict(media_report)
    pending_report["planned_files"] = [
        dict(item, status="pending") if item.get("kind") == "avatar" else item
        for item in media_report["planned_files"]
    ]
    with pytest.raises(RowTransformError, match="not approved"):
        transform_avatar_media_asset_row(
            {"id": 7, "avatar_url": f"/uploads/avatars/{AVATAR_FILENAME}"},
            media_report=pending_report,
        )



def test_oversized_legacy_media_names_are_rejected_without_truncation(
    media_report: dict,
) -> None:
    filename = "u_7_" + "x" * 260 + ".jpg"
    media_hash = hashlib.sha256(b"oversized filename media").hexdigest()
    extended_report = dict(media_report)
    extended_report["planned_files"] = list(media_report["planned_files"]) + [
        {
            "kind": "media",
            "legacy_filename": filename,
            "stored_name": _target_name(filename),
            "status": "approved",
            "byte_size": len(b"oversized filename media"),
            "sha256": media_hash,
            "mime_type": "image/jpeg",
            "checksum_verified": True,
        }
    ]
    source_row = {
        "filename": filename,
        "user_id": 7,
        "sha256": media_hash,
        "mime": "image/jpeg",
        "status": "approved",
        "provider": "legacy-reviewer",
        "categories": "[]",
        "moderated_at": "2026-12-23T10:00:00+00:00",
        "created_at": "2026-12-22T10:00:00+00:00",
        "reviewed_by": None,
        "reviewed_at": None,
    }

    with pytest.raises(RowTransformError, match="exceeds target length 255"):
        transform_media_asset_row(source_row, media_report=extended_report)


def test_oversized_legacy_avatar_names_are_rejected_without_truncation(
    media_report: dict,
) -> None:
    filename = "u_7_" + "x" * 260 + ".png"
    extended_report = dict(media_report)
    extended_report["planned_files"] = list(media_report["planned_files"]) + [
        {
            "kind": "avatar",
            "user_id": 7,
            "legacy_filename": filename,
            "stored_name": _target_name(filename),
            "status": "approved",
            "byte_size": 18,
            "sha256": hashlib.sha256(b"avatar media bytes").hexdigest(),
            "mime_type": "image/png",
            "checksum_computed": True,
        }
    ]

    with pytest.raises(RowTransformError, match="exceeds target length 255"):
        transform_avatar_media_asset_row(
            {"id": 7, "avatar_url": f"/uploads/avatars/{filename}"},
            media_report=extended_report,
        )
