import asyncio
from pathlib import Path
import tempfile

import pytest

from app.config import get_settings
from app.services import media_moderation as moderation


def test_prescreen_fails_closed_when_provider_is_not_configured(tmp_path, monkeypatch):
    settings = get_settings()
    monkeypatch.setattr(settings, "media_moderation_api_key", None)
    image = tmp_path / "image.png"
    image.write_bytes(b"\x89PNG\r\n\x1a\nminimal-image")
    result = asyncio.run(moderation.prescreen_media(image, "image/png"))
    assert result.provider == "manual-review"
    assert result.flagged is None
    assert result.categories == {}
    assert result.error_code == "provider_not_configured"


def test_taxonomy_review_is_recorded_but_never_auto_approved(tmp_path, monkeypatch):
    settings = get_settings()
    monkeypatch.setattr(settings, "media_moderation_api_key", "test-key")
    monkeypatch.setattr(settings, "media_moderation_model", "omni-moderation-latest")
    monkeypatch.setattr(settings, "media_vision_model", "gpt-5.4-mini")
    image = tmp_path / "image.png"
    image.write_bytes(b"\x89PNG\r\n\x1a\nminimal-image")

    async def allow_visual_policy(images, *, api_key, model):
        assert len(images) == 1
        assert api_key == "test-key"
        assert model == "gpt-5.4-mini"
        return "ALLOW"

    async def flag_taxonomy(images, *, api_key, model):
        assert len(images) == 1
        assert api_key == "test-key"
        assert model == "omni-moderation-latest"
        return "REVIEW", {"violence": True}

    monkeypatch.setattr(moderation, "_visual_policy_check", allow_visual_policy)
    monkeypatch.setattr(moderation, "_moderate_image_batch", flag_taxonomy)
    result = asyncio.run(moderation.prescreen_media(image, "image/png"))
    assert result.provider == "openai-moderation:omni-moderation-latest"
    assert result.flagged is True
    assert result.categories == {"violence": True}
    assert result.checked_at is not None


def test_visual_policy_block_stops_before_taxonomy_check(tmp_path, monkeypatch):
    settings = get_settings()
    monkeypatch.setattr(settings, "media_moderation_api_key", "test-key")
    monkeypatch.setattr(settings, "media_moderation_model", "omni-moderation-latest")
    monkeypatch.setattr(settings, "media_vision_model", "gpt-5.4-mini")
    image = tmp_path / "image.png"
    image.write_bytes(b"\x89PNG\r\n\x1a\nminimal-image")

    async def block_visual_policy(images, *, api_key, model):
        assert len(images) == 1
        return "BLOCK"

    async def taxonomy_must_not_run(*_args, **_kwargs):
        raise AssertionError("Taxonomy must not run after a visual BLOCK.")

    monkeypatch.setattr(moderation, "_visual_policy_check", block_visual_policy)
    monkeypatch.setattr(moderation, "_moderate_image_batch", taxonomy_must_not_run)
    result = asyncio.run(moderation.prescreen_media(image, "image/png"))
    assert result.flagged is True
    assert result.categories == {"visual_policy": True}
    assert result.provider == "openai-vision:gpt-5.4-mini"


def test_video_prescreen_samples_frames_and_aggregates_flags(tmp_path, monkeypatch):
    settings = get_settings()
    monkeypatch.setattr(settings, "media_moderation_api_key", "test-key")
    monkeypatch.setattr(settings, "media_moderation_model", "omni-moderation-latest")
    monkeypatch.setattr(settings, "media_vision_model", "gpt-5.4-mini")
    video = tmp_path / "sample.mp4"
    video.write_bytes(b"test-video-placeholder")
    temporary = tempfile.TemporaryDirectory(dir=tmp_path)
    frame1 = Path(temporary.name) / "frame-1.jpg"
    frame2 = Path(temporary.name) / "frame-2.jpg"
    frame1.write_bytes(b"frame-one")
    frame2.write_bytes(b"frame-two")
    frames = moderation._TemporaryFrameList([frame1, frame2], temporary)
    visual_calls = 0
    taxonomy_calls = 0

    async def extract(_path):
        return frames

    async def allow_visual_policy(images, *, api_key, model):
        nonlocal visual_calls
        visual_calls += 1
        assert len(images) == 2
        assert model == "gpt-5.4-mini"
        return "ALLOW"

    async def flag_taxonomy(images, *, api_key, model):
        nonlocal taxonomy_calls
        taxonomy_calls += 1
        assert len(images) == 2
        return "REVIEW", {"violence": True}

    monkeypatch.setattr(moderation, "_extract_video_frames", extract)
    monkeypatch.setattr(moderation, "_visual_policy_check", allow_visual_policy)
    monkeypatch.setattr(moderation, "_moderate_image_batch", flag_taxonomy)
    result = asyncio.run(moderation.prescreen_media(video, "video/mp4"))
    assert visual_calls == 1
    assert taxonomy_calls == 1
    assert result.flagged is True
    assert result.categories == {"violence": True}
    assert result.checked_at is not None


def test_video_prescreen_falls_back_to_manual_review_when_ffmpeg_unavailable(tmp_path, monkeypatch):
    settings = get_settings()
    monkeypatch.setattr(settings, "media_moderation_api_key", "test-key")
    video = tmp_path / "sample.mp4"
    video.write_bytes(b"test-video-placeholder")

    async def unavailable(_path):
        raise RuntimeError("video_tools_unavailable")

    monkeypatch.setattr(moderation, "_extract_video_frames", unavailable)
    result = asyncio.run(moderation.prescreen_media(video, "video/mp4"))
    assert result.provider == "manual-review"
    assert result.flagged is None
    assert result.error_code == "provider_or_video_processing_unavailable"


def test_video_frame_sampler_rejects_clips_longer_than_legacy_limit(tmp_path, monkeypatch):
    video = tmp_path / "too-long.mp4"
    video.write_bytes(b"test-video-placeholder")
    monkeypatch.setattr(moderation.shutil, "which", lambda name: f"/usr/bin/{name}")

    async def long_video_metadata(*_args, **_kwargs):
        return 0, b'{"format":{"duration":"60.1"}}', b""

    monkeypatch.setattr(moderation, "_run_process", long_video_metadata)
    with pytest.raises(RuntimeError, match="video_duration_out_of_range"):
        asyncio.run(moderation._extract_video_frames(video))
