from __future__ import annotations

import re
from pathlib import Path

from app.main import app


REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
API_SOURCE_GLOBS = (
    "lib/features/**/data/api_*_repository.dart",
    "lib/features/memories/data/php_memory_repository.dart",
    "lib/services/auth_service.dart",
)
API_CALL_RE = re.compile(
    r"\b(?P<client>_?api|_?apiClient)\s*\.\s*"
    r"(?P<method>get|post|put|patch|delete|upload|uploadFile|upload_file)"
    r"\s*\(\s*(?P<quote>['\"])(?P<path>.*?)(?P=quote)",
    re.DOTALL,
)

API_UPLOAD_ENDPOINT_RE = re.compile(
    r"\b(?P<client>_?api|_?apiClient)\s*\.\s*uploadFile"
    r"\s*\([^)]*?\bendpoint\s*:\s*"
    r"""(?P<quote>['"])(?P<path>.*?)(?P=quote)""",
    re.DOTALL,
)


def _normalize_flutter_path(path: str) -> str:
    """Convert Dart interpolation segments into FastAPI path-template segments."""
    normalized = re.sub(r"\$\{[^{}]*\}|\$[A-Za-z_]\w*", "{}", path)
    return "/api/" + normalized.strip("/")


def _normalize_openapi_path(path: str) -> str:
    return re.sub(r"\{[^{}]+\}", "{}", path)


def test_literal_flutter_api_calls_are_implemented_by_python() -> None:
    """Discover literal calls in Flutter API repositories instead of relying only on a hand list."""
    source_files = sorted(
        {
            source
            for pattern in API_SOURCE_GLOBS
            for source in REPOSITORY_ROOT.glob(pattern)
            if source.is_file()
        }
    )
    assert source_files, "No Flutter API source files were discovered."

    flutter_operations: dict[tuple[str, str], list[str]] = {}
    for source in source_files:
        text = source.read_text(encoding="utf-8")
        source_label = source.relative_to(REPOSITORY_ROOT).as_posix()
        for match in API_CALL_RE.finditer(text):
            method = match.group("method").lower()
            if method.startswith("upload"):
                method = "post"
            path = _normalize_flutter_path(match.group("path"))
            flutter_operations.setdefault((path, method), []).append(source_label)
        # ApiClient.uploadFile receives its HTTP route as the named endpoint argument.
        for match in API_UPLOAD_ENDPOINT_RE.finditer(text):
            path = _normalize_flutter_path(match.group("path"))
            flutter_operations.setdefault((path, "post"), []).append(source_label)

    assert flutter_operations, "No literal Flutter API calls were discovered."

    required_uploads = {
        ("/api/uploads/media", "post"),
        ("/api/uploads/avatar", "post"),
    }
    missing_uploads = sorted(required_uploads - set(flutter_operations))
    assert not missing_uploads, (
        "Flutter multipart upload endpoints were not discovered: "
        f"{missing_uploads}"
    )

    python_operations = {
        (_normalize_openapi_path(path), method)
        for path, methods in app.openapi()["paths"].items()
        for method in methods
    }
    missing = [
        {
            "method": method.upper(),
            "path": path,
            "flutter_sources": sorted(set(sources)),
        }
        for (path, method), sources in sorted(flutter_operations.items())
        if (_normalize_openapi_path(path), method) not in python_operations
    ]

    assert not missing, (
        "Flutter calls endpoints or HTTP methods that Python does not expose: "
        f"{missing}"
    )
