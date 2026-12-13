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

@pytest.mark.parametrize(
    ("dwell_seconds", "expected_points"),
    [
        (0.0, 0),
        (2.999999, 0),
        (3.000001, 1),
        (3600.0, 1),
    ],
)
def test_stop_view_precise_boundary_values(
    dwell_seconds, expected_points
):
    """Check precise dwell-time boundaries."""
    result = ScoringEngine.calculatePoints(
        "STOP_VIEW",
        dwell_seconds,
    )

    assert result == expected_points


def test_negative_infinity_duration_is_rejected():
    """Negative infinity must not be accepted."""

    with pytest.raises(
        ValueError,
        match="finite, non-negative dwell time",
    ):
        ScoringEngine.calculatePoints(
            "STOP_VIEW",
            float("-inf"),
        )


def test_unsupported_event_type_is_rejected():
    """Unknown events must not receive points."""

    with pytest.raises(
        ValueError,
        match="Unsupported event type",
    ):
        ScoringEngine.calculatePoints("UNKNOWN_EVENT")
