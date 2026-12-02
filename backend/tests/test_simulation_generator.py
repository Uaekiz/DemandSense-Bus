
"""Automated tests for the synthetic data generator."""

from datetime import datetime, timezone

import pytest

from app.simulation.generator import generate_scenario
from app.services.baseline import BaselineEvaluator
from app.services.scoring import ScoringEngine


REFERENCE_TIME = datetime(
    2026, 12, 1, 12, 0, tzinfo=timezone.utc
)


@pytest.mark.parametrize(
    "scenario, expected_score, expected_category",
    [
        ("quieter", 7, "QUIETER"),
        ("normal", 10, "NORMAL"),
        ("busier", 20, "BUSIER"),
    ],
)
def test_demand_scenarios(
    scenario, expected_score, expected_category
):
    result = generate_scenario(
        scenario=scenario,
        seed=42,
        reference_time=REFERENCE_TIME,
    )

    assert len(result["users"]) == 20
    assert len(result["historical_baselines"]) == 96
    assert len(result["events"]) == expected_score

    assert result["current_score"] == expected_score
    assert result["calculated_category"] == expected_category
    assert result["expected_category"] == expected_category

    actual = BaselineEvaluator.compareScores(
        result["current_score"],
        result["baseline_score"],
    )

    assert actual.category == expected_category
    assert actual.ratio == result["ratio"]


def test_unique_synthetic_users():
    result = generate_scenario(
        "busier",
        reference_time=REFERENCE_TIME,
    )

    emails = [user["email"] for user in result["users"]]

    assert len(emails) == 20
    assert len(set(emails)) == 20


def test_reproducibility():
    first = generate_scenario(
        "busier",
        seed=42,
        reference_time=REFERENCE_TIME,
    )

    second = generate_scenario(
        "busier",
        seed=42,
        reference_time=REFERENCE_TIME,
    )

    assert first == second


def test_generated_event_scoring():
    result = generate_scenario(
        "busier",
        reference_time=REFERENCE_TIME,
    )

    for event in result["events"]:
        calculated_points = ScoringEngine.calculatePoints(
            event_type=event["event_type"],
            dwell_seconds=event["dwell_seconds"],
        )

        assert calculated_points == event["points"]
        assert event["points"] == 1
        assert event["status"] == "ACCEPTED"


def test_events_within_rolling_window():
    result = generate_scenario(
        "busier",
        reference_time=REFERENCE_TIME,
    )

    for event in result["events"]:
        event_time = datetime.fromisoformat(
            event["server_timestamp"]
        )

        elapsed = (
            REFERENCE_TIME - event_time
        ).total_seconds()

        assert 0 <= elapsed < 900


def test_invalid_scenario():
    with pytest.raises(ValueError):
        generate_scenario(
            "invalid",
            reference_time=REFERENCE_TIME,
        )


def test_naive_reference_time_rejected():
    with pytest.raises(ValueError):
        generate_scenario(
            "normal",
            reference_time=datetime(2026, 12, 1, 12, 0),
        )
