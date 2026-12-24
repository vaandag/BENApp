from __future__ import annotations

from decimal import Decimal

import pytest
from sqlalchemy import BigInteger, Integer, String, Text

from scripts.sqlite_row_transform import RowTransformError, _target_value


def test_integer_targets_accept_only_lossless_integral_numeric_values() -> None:
    assert _target_value(12, Integer(), field="value") == 12
    assert _target_value(12.0, Integer(), field="value") == 12
    assert _target_value(Decimal("12.000"), Integer(), field="value") == 12
    assert _target_value(2**40, BigInteger(), field="value") == 2**40


@pytest.mark.parametrize("value", [True, 1.5, Decimal("1.1"), float("inf")])
def test_integer_targets_reject_ambiguous_or_out_of_range_values(value: object) -> None:
    with pytest.raises(RowTransformError):
        _target_value(value, Integer(), field="value")


def test_integer_targets_validate_postgresql_integer_ranges() -> None:
    with pytest.raises(RowTransformError, match="target integer range"):
        _target_value(2**31, Integer(), field="value")
    with pytest.raises(RowTransformError, match="target integer range"):
        _target_value(2**63, BigInteger(), field="value")


@pytest.mark.parametrize(
    ("value", "expected"),
    [
        (12, "12"),
        (12.5, "12.5"),
        (Decimal("12.50"), "12.50"),
    ],
)
def test_text_targets_stringify_only_unambiguous_numeric_values(
    value: object,
    expected: str,
) -> None:
    assert _target_value(value, String(20), field="value") == expected
    assert _target_value(value, Text(), field="value") == expected


@pytest.mark.parametrize("value", [True, float("nan"), float("inf"), object()])
def test_text_targets_reject_values_that_cannot_be_stringified_safely(
    value: object,
) -> None:
    with pytest.raises(RowTransformError):
        _target_value(value, Text(), field="value")
