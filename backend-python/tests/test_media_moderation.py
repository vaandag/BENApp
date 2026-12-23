import asyncio
from pathlib import Path
import tempfile

import pytest

from app.services import media_moderation as moderation
from app.config import get_settings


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


def test_image_prescreen_records_flags_but_never_auto_approves(tmp_path, monkeypatch):
    settings = get_settings()
    monkeypatch.setattr(settings, "media_moderation_api_key", "test-key")
    monkeypatch.setattr(settings, "media_moderation_model", "omni-moderation-latest")
    image = tmp_path / "image.png"
    image.write_bytes(b"\x89PNG\r\n\x1a\nminimal-image")

    async def flagged_image(_data, _mime, *, api_key, model):
        assert api_key == "test-key"
        assert model == "omni-moderation-latest"
        return True, {"violence": True, "sexual": False}

    monkeypatch.setattr(moderation, "_moderate_image_bytes", flagged_image)
    result = asyncio.run(moderation.prescreen_media(image, "image/png"))
    assert result.provider == "openai:omni-moderation-latest"
    assert result.flagged is True
    assert result.categories == {"violence": True, "sexual": False}
    assert result.checked_at is not None
    # Prescreen results are metadata only. The upload route keeps the asset
    # pending until a moderator explicitly approves it.


def test_video_prescreen_samples_frames_and_aggregates_flags(tmp_path, monkeypatch):
    settings = get_settings()
    monkeypatch.setattr(settings, "media_moderation_api_key", "test-key")
    monkeypatch.setattr(settings, "media_moderation_model", "omni-moderation-latest")
    video = tmp_path / "sample.mp4"
    video.write_bytes(b"test-video-placeholder")
    temporary = tempfile.TemporaryDirectory(dir=tmp_path)
    frame1 = Path(temporary.name) / "frame-1.jpg"
    frame2 = Path(temporary.name) / "frame-2.jpg"
    frame1.write_bytes(b"frame-one")
    frame2.write_bytes(b"frame-two")
    frames = moderation._TemporaryFrameList([frame1, frame2], temporary)

    async def extract(_path):
        return frames

    calls = 0
    async def inspect(_data, _mime, *, api_key, model):
        nonlocal calls
        calls += 1
        return calls == 2, {"violence": calls == 2}

    monkeypatch.setattr(moderation, "_extract_video_frames", extract)
    monkeypatch.setattr(moderation, "_moderate_image_bytes", inspect)
    result = asyncio.run(moderation.prescreen_media(video, "video/mp4"))
    assert calls == 2
    assert result.flagged is True
    assert result.categories == {"violence": True}
    assert result.provider == "openai:omni-moderation-latest"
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
