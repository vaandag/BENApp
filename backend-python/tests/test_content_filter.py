import pytest
from fastapi import HTTPException

from app.config import get_settings
from app.services.content_filter import enforce_text_moderation


def test_moderation_blocks_missing_or_invalid_production_terms(monkeypatch) -> None:
    settings = get_settings()
    monkeypatch.setattr(settings, "moderation_required", True)
    monkeypatch.setattr(settings, "moderation_blocked_terms_json", None)

    with pytest.raises(HTTPException) as missing:
        enforce_text_moderation("new public text", "memory")
    assert missing.value.status_code == 503
    assert missing.value.detail["code"] == "MODERATION_NOT_CONFIGURED"

    monkeypatch.setattr(settings, "moderation_blocked_terms_json", "not-json")
    with pytest.raises(HTTPException):
        enforce_text_moderation("new public text", "memory")


def test_moderation_uses_unicode_whole_word_matching(monkeypatch) -> None:
    settings = get_settings()
    monkeypatch.setattr(settings, "moderation_required", True)
    monkeypatch.setattr(settings, "moderation_blocked_terms_json", '["bad phrase", "şüpheli"]')

    with pytest.raises(HTTPException) as blocked:
        enforce_text_moderation("This is a BAD PHRASE here", "memory")
    assert blocked.value.status_code == 422
    assert blocked.value.detail["code"] == "CONTENT_NOT_ALLOWED"

    with pytest.raises(HTTPException):
        enforce_text_moderation("Bu şüpheli içerik", "memory")


def test_development_mode_can_disable_text_filter(monkeypatch) -> None:
    settings = get_settings()
    monkeypatch.setattr(settings, "moderation_required", False)
    monkeypatch.setattr(settings, "moderation_blocked_terms_json", None)
    enforce_text_moderation("anything in local test", "memory")
