
"""Reproducible synthetic scenarios for DemandSense Bus."""

import argparse
import random
from datetime import datetime, timedelta, timezone

from app.services.scoring import ScoringEngine
from app.services.baseline import BaselineEvaluator


LINE_ID = 1
STOP_ID = 101
USER_COUNT = 20
BASELINE_SCORE = 10.0

SCENARIOS = {
    "quieter": 7,
    "normal": 10,
    "busier": 20,
}


def generate_users():
    """Generate 20 distinct synthetic user records."""
    return [
        {
            "email": f"synthetic{i:02d}@demandsense.local",
            "display_name": f"Synthetic User {i:02d}",
            "role": "user",
        }
        for i in range(1, USER_COUNT + 1)
    ]


def generate_baselines():
    """Generate historical baselines for all 96 time slots."""
    return [
        {
            "line_id": LINE_ID,
            "slot_index": slot,
            "baseline_score": BASELINE_SCORE,
        }
        for slot in range(96)
    ]


def generate_scenario(
    scenario="busier",
    seed=42,
    reference_time=None,
):
    """Generate a deterministic synthetic demand scenario."""

    if scenario not in SCENARIOS:
        raise ValueError(f"Unsupported scenario: {scenario}")

    if reference_time is None:
        reference_time = datetime.now(timezone.utc)

    if reference_time.tzinfo is None:
        raise ValueError("reference_time must be timezone-aware")

    reference_time = reference_time.astimezone(timezone.utc)

    rng = random.Random(seed)

    users = generate_users()
    baselines = generate_baselines()

    active_count = SCENARIOS[scenario]
    selected_users = rng.sample(users, active_count)

    events = []

    for index, user in enumerate(selected_users):
        event_time = reference_time - timedelta(
            seconds=5 * (index + 1)
        )

        dwell_seconds = 3.0

        # Use the actual project scoring engine.
        points = ScoringEngine.calculatePoints(
            event_type="STOP_VIEW",
            dwell_seconds=dwell_seconds,
        )

        events.append(
            {
                "user_email": user["email"],
                "line_id": LINE_ID,
                "stop_id": STOP_ID,
                "event_type": "STOP_VIEW",
                "dwell_seconds": dwell_seconds,
                "status": "ACCEPTED",
                "points": points,
                "server_timestamp": event_time.isoformat(),
            }
        )

    current_score = sum(event["points"] for event in events)

    # Use the actual project baseline evaluator.
    comparison = BaselineEvaluator.compareScores(
        current_score=current_score,
        baseline_score=BASELINE_SCORE,
    )

    return {
        "scenario": scenario,
        "seed": seed,
        "reference_time": reference_time.isoformat(),
        "users": users,
        "historical_baselines": baselines,
        "events": events,
        "current_score": current_score,
        "baseline_score": BASELINE_SCORE,
        "ratio": comparison.ratio,
        "expected_category": scenario.upper(),
        "calculated_category": comparison.category,
    }


def main():
    parser = argparse.ArgumentParser(
        description="DemandSense Bus Synthetic Data Generator"
    )

    parser.add_argument(
        "--scenario",
        choices=SCENARIOS.keys(),
        default="busier",
    )

    parser.add_argument("--seed", type=int, default=42)

    args = parser.parse_args()

    result = generate_scenario(
        scenario=args.scenario,
        seed=args.seed,
    )

    print("=" * 50)
    print("DEMANDSENSE BUS - SYNTHETIC DATA GENERATOR")
    print("=" * 50)

    print(f"Scenario            : {result['scenario']}")
    print(f"Random seed         : {result['seed']}")
    print(f"Generated users     : {len(result['users'])}")
    print(f"Baseline slots      : {len(result['historical_baselines'])}")
    print(f"Interaction events  : {len(result['events'])}")
    print(f"Current score       : {result['current_score']}")
    print(f"Baseline score      : {result['baseline_score']}")
    print(f"Demand ratio        : {result['ratio']:.2f}")
    print(f"Expected category   : {result['expected_category']}")
    print(f"Calculated category : {result['calculated_category']}")

    print("=" * 50)

    if result["expected_category"] != result["calculated_category"]:
        raise SystemExit("FAIL: Demand category mismatch")

    print("PASS: Real scoring and baseline evaluation successful")


if __name__ == "__main__":
    main()
