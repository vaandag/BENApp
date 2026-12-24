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



PREG_MATCH_ROUTE_RE = re.compile(
    r"""preg_match\s*\(\s*(['"])(?P<pattern>[^'"]+)\1\s*,\s*\$path"""
)
METHOD_EQUAL_RE = re.compile(r"""\$method\s*===\s*(['"])([A-Z]+)\1""")
METHOD_LIST_RE = re.compile(
    r"""in_array\s*\(\s*\$method\s*,\s*\[(?P<methods>[^\]]+)\]""",
    re.DOTALL,
)
METHOD_LITERAL_RE = re.compile(r"""(['"])(GET|POST|PUT|PATCH|DELETE|OPTIONS|HEAD)\1""")


def _regex_to_path_template(pattern: str) -> str:
    """Translate the constrained PHP route regex subset into a path template."""
    if len(pattern) < 3:
        raise AssertionError(f"Unexpected PHP route regex: {pattern!r}")
    expression = pattern[1:-1]
    expression = expression.removeprefix("^").removesuffix("$")
    expression = expression.replace(r"\/", "/")
    expression = re.sub(
        r"\((?:\?:)?[^()]*\)(?:[+*?]|\{\d+(?:,\d*)?\})?",
        "{}",
        expression,
    )
    expression = re.sub(
        r"\[[^\]]+\](?:[+*?]|\{\d+(?:,\d*)?\})?",
        "{}",
        expression,
    )
    expression = re.sub(r"/+", "/", expression)
    if any(token in expression for token in ("^", "$", "(", ")", "[", "]", "|")):
        raise AssertionError(
            f"PHP dynamic route regex needs an explicit translator rule: {pattern!r}"
        )
    return _normalize_path(expression)


def _php_dynamic_route_inventory() -> tuple[dict[tuple[str, str], list[str]], int]:
    routes: dict[tuple[str, str], list[str]] = defaultdict(list)
    pattern_count = 0
    for relative in PHP_ROUTE_FILES:
        content = (REPOSITORY_ROOT / relative).read_text(encoding="utf-8")
        for match in PREG_MATCH_ROUTE_RE.finditer(content):
            pattern_count += 1
            tail = content[match.end() : match.end() + 500]
            # Only inspect this if-condition. Looking ahead a fixed number of
            # characters can accidentally capture the method of a later route.
            condition_end = tail.find("{")
            if condition_end >= 0:
                tail = tail[:condition_end]
            methods = [
                method_match.group(2)
                for method_match in METHOD_EQUAL_RE.finditer(tail)
            ]
            method_list = METHOD_LIST_RE.search(tail)
            if method_list:
                methods.extend(
                    method_match.group(2)
                    for method_match in METHOD_LITERAL_RE.finditer(
                        method_list.group("methods")
                    )
                )
            if not methods:
                # Not every preg_match in a route module is a path dispatcher;
                # some validate bearer tokens, MIME types, URLs or request fields.
                continue
            path = _regex_to_path_template(match.group("pattern"))
            for method in sorted(set(methods)):
                routes[(path, method.lower())].append(relative)
    return dict(routes), pattern_count


def test_every_dynamic_php_route_is_exposed_by_python() -> None:
    """Compare PHP regex path dispatchers with FastAPI path-parameter routes."""
    php_routes, pattern_count = _php_dynamic_route_inventory()
    python_routes = _python_route_inventory()

    assert pattern_count >= 20, (
        "The PHP route parser found unexpectedly few preg_match expressions; "
        "inspect the legacy router source files."
    )
    assert len(php_routes) >= 20, (
        "The PHP route parser found unexpectedly few dynamic route/method pairs."
    )

    missing = [
        {
            "path_template": path,
            "method": method.upper(),
            "php_sources": sorted(sources),
        }
        for (path, method), sources in sorted(php_routes.items())
        if (path, method) not in python_routes
    ]

    assert not missing, (
        "Dynamic PHP route branches are missing from the Python OpenAPI contract: "
        f"{missing}"
    )
