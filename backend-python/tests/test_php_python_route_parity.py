from __future__ import annotations

import re
from collections import defaultdict
from pathlib import Path

from app.main import app


REPOSITORY_ROOT = Path(__file__).resolve().parents[2]
PHP_ROUTE_FILES = (
    "backend/modules/connect/routes.php",
    "backend/modules/economy/routes.php",
    "backend/modules/identity/routes.php",
    "backend/modules/media/routes.php",
    "backend/modules/memories/routes.php",
    "backend/modules/progression/routes.php",
    "backend/modules/social/routes.php",
    "backend/modules/trust/routes.php",
    "backend/modules/world/routes.php",
)
STATIC_ROUTE_RE = re.compile(
    r"""\$path\s*===\s*(['"])(?P<path>.*?)\1\s*&&\s*\$method\s*===\s*(['"])(?P<method>[A-Z]+)\3"""
)
DYNAMIC_ROUTE_RE = re.compile(
    r"""preg_match\s*\(\s*(['"])(?P<pattern>.*?)\1\s*,\s*\$path""",
    re.DOTALL,
)


def _normalize_path(path: str) -> str:
    """Compare parameterized paths without requiring identical parameter names."""
    path = path.removeprefix("/api/")
    path = path.strip("/")
    path = re.sub(r"\{[^{}]+\}", "{}", path)
    return "/" + path if path else "/"


def _php_route_inventory() -> tuple[dict[tuple[str, str], list[str]], int]:
    routes: dict[tuple[str, str], list[str]] = defaultdict(list)
    dynamic_pattern_count = 0
    for relative in PHP_ROUTE_FILES:
        source = REPOSITORY_ROOT / relative
        if not source.is_file():
            raise AssertionError(f"Legacy PHP route source is missing: {relative}")
        content = source.read_text(encoding="utf-8")
        for match in STATIC_ROUTE_RE.finditer(content):
            key = (
                _normalize_path(match.group("path")),
                match.group("method").lower(),
            )
            routes[key].append(relative)
        dynamic_pattern_count += sum(
            1 for _ in DYNAMIC_ROUTE_RE.finditer(content)
        )
    return dict(routes), dynamic_pattern_count


def _python_route_inventory() -> set[tuple[str, str]]:
    operations: set[tuple[str, str]] = set()
    for path, methods in app.openapi()["paths"].items():
        normalized = _normalize_path(path)
        for method in methods:
            operations.add((normalized, method.lower()))
    return operations


def test_every_static_php_route_is_exposed_by_python() -> None:
    """Compare literal legacy PHP path/method branches to FastAPI OpenAPI."""
    php_routes, dynamic_pattern_count = _php_route_inventory()
    python_routes = _python_route_inventory()

    assert len(php_routes) >= 50, (
        "The PHP route parser found unexpectedly few literal routes; "
        "the legacy router syntax may have changed."
    )
    assert dynamic_pattern_count >= 10, (
        "The PHP route parser found unexpectedly few dynamic patterns; "
        "inspect the legacy route source files."
    )

    missing = [
        {
            "path": path,
            "method": method.upper(),
            "php_sources": sorted(sources),
        }
        for (path, method), sources in sorted(php_routes.items())
        if (path, method) not in python_routes
    ]

    assert not missing, (
        "Static PHP route branches are missing from the Python OpenAPI contract: "
        f"{missing}"
    )
