from datetime import datetime
from decimal import Decimal

import pytest

from app.services.baseline import BaselineEvaluator, DemandComparison


@pytest.mark.parametrize(
    ("timestamp", "expected_slot"),
    [
        ("2026-11-30T09:14:59+00:00", 48),
        ("2026-11-30T09:15:00+00:00", 49),
        ("2026-11-30T20:59:59+00:00", 95),
        ("2026-11-30T21:00:00+00:00", 0),
    ],
)
def test_slot_index_uses_istanbul_local_time(timestamp, expected_slot):
    assert BaselineEvaluator.slot_index(datetime.fromisoformat(timestamp)) == expected_slot


def test_slot_index_rejects_naive_timestamp():
    with pytest.raises(ValueError, match="timezone-aware"):
        BaselineEvaluator.slot_index(datetime(2026, 11, 30, 9, 15))


@pytest.mark.parametrize(
    ("current_score", "baseline_score", "category", "ratio"),
    [
        (7, 10, "QUIETER", 0.7),
        (8, 10, "NORMAL", 0.8),
        (12, 10, "NORMAL", 1.2),
        (13, 10, "BUSIER", 1.3),
        (799, 1000, "QUIETER", 0.799),
        (1201, 1000, "BUSIER", 1.201),
        (2, Decimal("2.5"), "NORMAL", 0.8),
        (0, 10, "QUIETER", 0.0),
        (4, None, "INSUFFICIENT_DATA", None),
        (4, 0, "INSUFFICIENT_DATA", None),
    ],
)
def test_compare_scores(current_score, baseline_score, category, ratio):
    result = BaselineEvaluator.compareScores(current_score, baseline_score)

    assert result == DemandComparison(category, ratio)


def test_calculate_ratio_returns_an_unrounded_decimal():
    ratio = BaselineEvaluator.calculateRatio(799, Decimal("1000"))

    assert isinstance(ratio, Decimal)
    assert ratio == Decimal("0.799")

@pytest.mark.parametrize(
    ("current_score", "baseline_score", "expected_category", "expected_ratio"),
    [
        (799999, 1000000, "QUIETER", 0.799999),
        (800001, 1000000, "NORMAL", 0.800001),
        (1199999, 1000000, "NORMAL", 1.199999),
        (1200001, 1000000, "BUSIER", 1.200001),
        (10, -10, "INSUFFICIENT_DATA", None),
        (10, Decimal("NaN"), "INSUFFICIENT_DATA", None),
        (10, Decimal("Infinity"), "INSUFFICIENT_DATA", None),
        (10, Decimal("-Infinity"), "INSUFFICIENT_DATA", None),
    ],
)
def test_baseline_precise_boundary_and_invalid_values(
    current_score,
    baseline_score,
    expected_category,
    expected_ratio,
):
    """Verify precise category thresholds and unusable baselines."""

    result = BaselineEvaluator.compareScores(
        current_score,
        baseline_score,
    )

    assert result == DemandComparison(
        category=expected_category,
        ratio=expected_ratio,
    )
