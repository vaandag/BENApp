import asyncio
import base64
import json
import math
import shutil
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Any

import httpx

from app.config import get_settings


@dataclass(frozen=True)
class MediaPrescreenResult:
    provider: str
    flagged: bool | None
    categories: dict[str, bool]
    checked_at: Any = None
    error_code: str = ""


def _manual_review(error_code: str = "") -> MediaPrescreenResult:
    # Never auto-approve when the provider is unavailable or cannot inspect
    # the media. Uploads stay in the private review queue.
    return MediaPrescreenResult(
        provider="manual-review",
        flagged=None,
        categories={},
        checked_at=None,
        error_code=error_code,
    )


async def _run_process(*args: str, timeout_seconds: float = 12.0) -> tuple[int, bytes, bytes]:
    process = await asyncio.create_subprocess_exec(
        *args,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.PIPE,
    )
    try:
        stdout, stderr = await asyncio.wait_for(process.communicate(), timeout=timeout_seconds)
    except TimeoutError:
        process.kill()
        await process.communicate()
        raise RuntimeError("media_tool_timeout") from None
    return int(process.returncode or 0), stdout, stderr


async def _extract_video_frames(path: Path) -> list[Path]:
    ffprobe = shutil.which("ffprobe")
    ffmpeg = shutil.which("ffmpeg")
    if not ffprobe or not ffmpeg:
        raise RuntimeError("video_tools_unavailable")

    code, stdout, _ = await _run_process(
        ffprobe,
        "-v", "error",
        "-show_entries", "format=duration",
        "-of", "json",
        str(path),
        timeout_seconds=10,
    )
    if code != 0:
        raise RuntimeError("video_metadata_unavailable")
    try:
        metadata = json.loads(stdout.decode("utf-8"))
        duration = float(metadata["format"]["duration"])
    except (UnicodeError, ValueError, TypeError, KeyError):
        raise RuntimeError("video_metadata_invalid") from None
    if not 0.1 <= duration <= 60:
        raise RuntimeError("video_duration_out_of_range")

    # Match the legacy PHP moderation pipeline: inspect one frame per second
    # across the complete accepted clip rather than sparsely sampling long video.
    frame_count = max(1, math.ceil(duration))
    temporary = tempfile.TemporaryDirectory(
        prefix="ben-moderation-frames-",
        dir=path.parent,
    )
    frame_paths: list[Path] = []
    try:
        frame_root = Path(temporary.name)
        for index in range(frame_count):
            timestamp = min(index + 0.5, duration - 0.05)
            frame_path = frame_root / f"frame-{index:02d}.jpg"
            code, _, _ = await _run_process(
                ffmpeg,
                "-nostdin",
                "-hide_banner",
                "-loglevel", "error",
                "-ss", f"{timestamp:.3f}",
                "-i", str(path),
                "-frames:v", "1",
                "-vf", "scale='min(640,iw)':-2",
                "-q:v", "5",
                "-y",
                str(frame_path),
                timeout_seconds=12,
            )
            if code == 0 and frame_path.is_file() and frame_path.stat().st_size > 0:
                frame_paths.append(frame_path)
        if not frame_paths:
            raise RuntimeError("video_frame_extraction_failed")
        # Copy sampled frames into a second short-lived path object owner so
        # callers can moderate them while the TemporaryDirectory is alive.
        return _TemporaryFrameList(frame_paths, temporary)  # type: ignore[return-value]
    except Exception:
        temporary.cleanup()
        raise


class _TemporaryFrameList(list[Path]):
    def __init__(self, values: list[Path], owner: Any):
        super().__init__(values)
        self._owner = owner

    def close(self) -> None:
        self._owner.cleanup()


async def _moderate_image_bytes(
    image_bytes: bytes,
    mime_type: str,
    *,
    api_key: str,
    model: str,
) -> tuple[bool, dict[str, bool]]:
    encoded = base64.b64encode(image_bytes).decode("ascii")
    data_url = f"data:{mime_type};base64,{encoded}"
    settings = get_settings()
    async with httpx.AsyncClient(timeout=float(settings.media_moderation_timeout_seconds)) as client:
        response = await client.post(
            "https://api.openai.com/v1/moderations",
            headers={
                "Authorization": f"Bearer {api_key}",
                "User-Agent": "BENApp-API/1.0",
            },
            json={
                "model": model,
                "input": [{
                    "type": "image_url",
                    "image_url": {"url": data_url},
                }],
            },
        )
        response.raise_for_status()
        data = response.json()
    results = data.get("results") if isinstance(data, dict) else None
    if not isinstance(results, list) or not results or not isinstance(results[0], dict):
        raise RuntimeError("moderation_response_invalid")
    result = results[0]
    raw_categories = result.get("categories")
    categories = {
        str(key): bool(value)
        for key, value in raw_categories.items()
        if isinstance(key, str)
    } if isinstance(raw_categories, dict) else {}
    flagged = result.get("flagged")
    if not isinstance(flagged, bool):
        raise RuntimeError("moderation_response_invalid")
    return flagged, categories


async def prescreen_media(path: Path, mime_type: str) -> MediaPrescreenResult:
    settings = get_settings()
    api_key = (settings.media_moderation_api_key or "").strip()
    model = (settings.media_moderation_model or "").strip()
    if not api_key:
        return _manual_review("provider_not_configured")
    if not model:
        return _manual_review("provider_model_not_configured")

    frame_owner: _TemporaryFrameList | None = None
    try:
        candidates: list[tuple[Path, str]]
        if mime_type.startswith("image/"):
            candidates = [(path, mime_type)]
        elif mime_type.startswith("video/"):
            frames = await _extract_video_frames(path)
            if not isinstance(frames, _TemporaryFrameList):
                return _manual_review("video_frame_sampling_unavailable")
            frame_owner = frames
            candidates = [(frame, "image/jpeg") for frame in frames]
        else:
            return _manual_review("media_type_not_supported_for_automatic_prescreen")

        aggregate_categories: dict[str, bool] = {}
        any_flagged = False
        for candidate, image_mime in candidates:
            if candidate.stat().st_size > 20 * 1024 * 1024:
                return _manual_review("moderation_payload_too_large")
            flagged, categories = await _moderate_image_bytes(
                candidate.read_bytes(),
                image_mime,
                api_key=api_key,
                model=model,
            )
            any_flagged = any_flagged or flagged
            for key, value in categories.items():
                aggregate_categories[key] = aggregate_categories.get(key, False) or value

        # A negative prescreen is not a final publication approval. Policy,
        # context and edge cases still require a human reviewer.
        from datetime import UTC, datetime
        return MediaPrescreenResult(
            provider=f"openai:{model}",
            flagged=any_flagged,
            categories=aggregate_categories,
            checked_at=datetime.now(UTC),
            error_code="",
        )
    except (OSError, RuntimeError, httpx.HTTPError, ValueError):
        return _manual_review("provider_or_video_processing_unavailable")
    finally:
        if frame_owner is not None:
            frame_owner.close()
