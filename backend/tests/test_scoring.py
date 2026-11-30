import pytest

from app.services.scoring import ScoringEngine


@pytest.mark.parametrize(
    ("dwell_seconds", "expected_points"),
    [(2.9, 0), (3.0, 1), (4.2, 1)],
)
def test_stop_view_score(dwell_seconds, expected_points):
    assert ScoringEngine.calculatePoints("STOP_VIEW", dwell_seconds) == expected_points


def test_direct_line_tracking_score():
    assert ScoringEngine.calculatePoints("LINE_TRACKING") == 3


@pytest.mark.parametrize("dwell_seconds", [None, -1.0, float("nan"), float("inf")])
def test_invalid_stop_view_duration_is_rejected(dwell_seconds):
    with pytest.raises(ValueError, match="finite, non-negative dwell time"):
        ScoringEngine.calculatePoints("STOP_VIEW", dwell_seconds)
