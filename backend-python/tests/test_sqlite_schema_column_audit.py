from __future__ import annotations

from scripts.sqlite_schema_column_audit import build_column_audit


def _table(report: dict, source_name: str) -> dict:
    return next(
        item for item in report["tables"] if item["source_table"] == source_name
    )


def test_column_audit_covers_every_php_domain_table_without_source_only_columns() -> None:
    report = build_column_audit()

    assert report["live_database_opened"] is False
    assert report["postgresql_connection_opened"] is False
    assert report["data_rows_read"] is False
    assert report["import_performed"] is False
    assert report["rehearsal_ready"] is False
    assert report["source_table_count"] == 46
    assert report["table_count"] == 46
    assert report["mapped_column_count"] > 200
    assert report["columns_requiring_source_value_scan"] > 0
    assert report["columns_with_explicit_value_transforms"] >= 5
    assert report["target_only_column_count"] > 0
    assert report["structural_column_audit_passed"] is True, report["errors"]
    assert all(item["source_only_columns"] == [] for item in report["tables"])


def test_column_audit_records_explicit_legacy_field_renames() -> None:
    media = _table(build_column_audit(), "media_moderation_assets")
    media_pairs = {item["source"]: item["target"] for item in media["mapped_columns"]}
    assert media_pairs["filename"] == "stored_name"
    assert media_pairs["user_id"] == "owner_id"
    assert media_pairs["mime"] == "mime_type"
    assert media_pairs["provider"] == "moderation_provider"
    assert media_pairs["categories"] == "moderation_categories"
    assert media_pairs["moderated_at"] == "moderation_checked_at"

    ads = _table(build_column_audit(), "map_ad_campaigns")
    ad_pairs = {item["source"]: item["target"] for item in ads["mapped_columns"]}
    assert ad_pairs["lat"] == "latitude"
    assert ad_pairs["lng"] == "longitude"


def test_column_audit_identifies_required_type_conversions() -> None:
    memories = _table(build_column_audit(), "memories")
    memory_pairs = {item["source"]: item for item in memories["mapped_columns"]}
    assert memory_pairs["created_at"]["conversion"] == "parse_timestamp_normalize_utc"

    messages = _table(build_column_audit(), "messages")
    message_pairs = {item["source"]: item for item in messages["mapped_columns"]}
    assert message_pairs["is_read"]["conversion"] == "integer_0_1_to_boolean_validate_domain"

    media = _table(build_column_audit(), "media_moderation_assets")
    media_pairs = {item["source"]: item for item in media["mapped_columns"]}
    assert media_pairs["categories"]["conversion"] == "parse_json_text_validate_shape"
    assert media_pairs["categories"]["value_transform"] == (
        "parse_json_string_array_and_convert_names_to_boolean_category_map"
    )
    assert media_pairs["status"]["value_transform"] == (
        "map_review_to_pending_and_preserve_approved_rejected"
    )

    sessions = _table(build_column_audit(), "sessions")
    token = next(item for item in sessions["mapped_columns"] if item["source"] == "token")
    assert token["value_transform"] == (
        "preserve_valid_sha256_digest_or_sha256_hash_exact_legacy_bearer_bytes"
    )

    memories = _table(build_column_audit(), "memories")
    media_url = next(
        item for item in memories["mapped_columns"] if item["source"] == "media_url"
    )
    assert media_url["value_transform"] == (
        "map_php_source_filename_to_deterministic_python_stored_name_and_rewrite_protected_api_media_route"
    )

    lives = _table(build_column_audit(), "lives")
    place = next(item for item in lives["mapped_columns"] if item["source"] == "place")
    assert place["source_nullable"] is True
    assert place["target_nullable"] is False
    assert place["value_transform"] == (
        "replace_legacy_null_with_empty_string_to_match_python_non_null_default"
    )


def test_column_audit_requires_explicit_policies_for_new_media_fields() -> None:
    report = build_column_audit()
    media = _table(report, "media_moderation_assets")
    target_only = {item["column"]: item["policy"] for item in media["target_only_columns"]}

    assert target_only["id"] == "generate_target_primary_key"
    assert target_only["upload_id"] == "legacy_prefix_plus_32_hex_sha256_of_exact_legacy_filename_utf8"
    assert target_only["original_name"] == "label_as_legacy_filename_fallback"
    assert target_only["byte_size"] == "derive_from_verified_physical_source_file"
    assert target_only["approved_at"] == "copy_moderated_at_only_when_legacy_status_is_approved"

    users = _table(report, "users")
    user_target_only = {
        item["column"]: item["policy"] for item in users["target_only_columns"]
    }
    assert user_target_only["updated_at"] == "copy_source_created_at"

    comments = _table(report, "comments")
    comment_target_only = {
        item["column"]: item["policy"] for item in comments["target_only_columns"]
    }
    assert comment_target_only["created_at"] == (
        "copy_source_updated_at_because_legacy_php_stores_only_updated_at"
    )

def test_column_audit_marks_value_level_constraints_that_need_live_data_scans() -> None:
    report = build_column_audit()

    users = _table(report, "users")
    user_columns = {item["source"]: item for item in users["mapped_columns"]}
    assert user_columns["username"]["target_max_length"] == 64
    assert "scan_max_string_length_64" in user_columns["username"]["value_checks"]
    assert "scan_postgresql_int32_range" in user_columns["id"]["value_checks"]

    sessions = _table(report, "sessions")
    token = next(item for item in sessions["mapped_columns"] if item["source"] == "token")
    assert token["value_transform"] == (
        "preserve_valid_sha256_digest_or_sha256_hash_exact_legacy_bearer_bytes"
    )
    assert token["requires_source_value_scan"] is True

    memories = _table(report, "memories")
    created_at = next(
        item for item in memories["mapped_columns"] if item["source"] == "created_at"
    )
    assert "parse_every_timestamp_and_reject_ambiguous_timezone" in created_at["value_checks"]

