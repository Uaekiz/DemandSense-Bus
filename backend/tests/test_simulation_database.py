
"""PostgreSQL integration tests for synthetic demand scenarios."""

from datetime import datetime, timedelta, timezone

import pytest
from sqlalchemy import func, select

from app.db.models import (
    HistoricalBaseline,
    InteractionEvent,
    User,
)
from app.db.session import SessionLocal, engine
from app.services.baseline import BaselineEvaluator
from app.simulation.generator import (
    generate_scenario,
    generate_users,
)


REFERENCE_TIME = datetime(
    2026, 12, 1, 12, 0, tzinfo=timezone.utc
)


@pytest.fixture(scope="module", autouse=True)
def require_local_database():
    """Never run these integration tests against a remote database."""

    if (
        engine.url.host not in ("localhost", "127.0.0.1")
        or engine.url.database != "demandsense"
    ):
        pytest.fail(
            "Integration tests require the local demandsense database."
        )


def test_synthetic_users_exist():
    """Verify all 20 synthetic users exist in PostgreSQL."""

    expected_emails = {
        user["email"] for user in generate_users()
    }

    with SessionLocal() as db:
        users = db.execute(
            select(User.id, User.email).where(
                User.email.in_(expected_emails)
            )
        ).all()

    assert len(users) == 20
    assert {email for _, email in users} == expected_emails
    assert len({user_id for user_id, _ in users}) == 20


def test_historical_baselines_exist():
    """Verify all 96 baseline slots are seeded correctly."""

    with SessionLocal() as db:
        baselines = db.scalars(
            select(HistoricalBaseline)
            .where(HistoricalBaseline.line_id == 1)
            .order_by(HistoricalBaseline.slot_index)
        ).all()

    assert len(baselines) == 96
    assert [b.slot_index for b in baselines] == list(range(96))
    assert all(
        b.baseline_score == 10.0
        for b in baselines
    )


@pytest.mark.parametrize(
    "scenario_name, expected_score, expected_category",
    [
        ("quieter", 7, "QUIETER"),
        ("normal", 10, "NORMAL"),
        ("busier", 20, "BUSIER"),
    ],
)
def test_scenario_database_integration(
    scenario_name,
    expected_score,
    expected_category,
):
    """Insert and query real events, then roll back the transaction."""

    scenario = generate_scenario(
        scenario=scenario_name,
        seed=42,
        reference_time=REFERENCE_TIME,
    )

    email_list = [
        event["user_email"]
        for event in scenario["events"]
    ]

    inserted_ids = []
    inserted_records = []

    with SessionLocal() as db:
        try:
            users = db.scalars(
                select(User).where(
                    User.email.in_(email_list)
                )
            ).all()

            user_ids = {
                user.email: user.id
                for user in users
            }

            assert len(user_ids) == expected_score

            # Create temporary interaction records.
            for event in scenario["events"]:
                record = InteractionEvent(
                    user_id=user_ids[event["user_email"]],
                    line_id=event["line_id"],
                    stop_id=event["stop_id"],
                    event_type=event["event_type"],
                    dwell_seconds=event["dwell_seconds"],
                    status=event["status"],
                    points=event["points"],
                    server_timestamp=datetime.fromisoformat(
                        event["server_timestamp"]
                    ),
                )

                db.add(record)

                # Keep references before flushing.
                inserted_records.append(record)

            # Send the test rows to PostgreSQL.
            # They are still inside an uncommitted transaction.
            db.flush()

            # IDs are assigned after flush.
            inserted_ids = [
                record.id
                for record in inserted_records
            ]

            assert len(inserted_ids) == expected_score
            assert all(
                record_id is not None
                for record_id in inserted_ids
            )

            # Read back only the records inserted by this test.
            stored_score = db.scalar(
                select(
                    func.coalesce(
                        func.sum(InteractionEvent.points),
                        0,
                    )
                ).where(
                    InteractionEvent.id.in_(inserted_ids)
                )
            )

            stored_users = db.scalar(
                select(
                    func.count(
                        func.distinct(
                            InteractionEvent.user_id
                        )
                    )
                ).where(
                    InteractionEvent.id.in_(inserted_ids)
                )
            )

            assert stored_score == expected_score
            assert stored_users == expected_score

            comparison = BaselineEvaluator.evaluateDemand(
                db,
                line_id=1,
                current_score=int(stored_score),
                instant=REFERENCE_TIME,
            )
            assert comparison.baseline_score == 10.0
            assert comparison.category == expected_category
            assert comparison.ratio == expected_score / 10.0

        finally:
            # Never permanently save temporary test events.
            db.rollback()

    # Verify that rollback removed all temporary test rows.
    with SessionLocal() as db:
        remaining = db.scalar(
            select(
                func.count(InteractionEvent.id)
            ).where(
                InteractionEvent.id.in_(inserted_ids)
            )
        )

    assert remaining == 0


def test_evaluate_demand_selects_the_line_and_istanbul_slot():
    slot = BaselineEvaluator.slot_index(REFERENCE_TIME)
    with SessionLocal() as db:
        try:
            baseline = db.scalar(
                select(HistoricalBaseline).where(
                    HistoricalBaseline.line_id == 1,
                    HistoricalBaseline.slot_index == slot,
                )
            )
            assert baseline is not None
            baseline.baseline_score = 0.0
            db.flush()

            def evaluate(line_id, instant):
                return BaselineEvaluator.evaluateDemand(
                    db, line_id=line_id, current_score=10, instant=instant
                )

            zero_baseline = evaluate(1, REFERENCE_TIME)
            assert zero_baseline.category == "INSUFFICIENT_DATA"
            assert zero_baseline.baseline_score is None
            assert zero_baseline.ratio is None

            next_slot = evaluate(1, REFERENCE_TIME + timedelta(minutes=15))
            assert next_slot.category == "NORMAL"
            assert next_slot.baseline_score == 10.0
            assert next_slot.ratio == 1.0

            missing_baseline = evaluate(-1, REFERENCE_TIME)
            assert missing_baseline.category == "INSUFFICIENT_DATA"
            assert missing_baseline.baseline_score is None
            assert missing_baseline.ratio is None
        finally:
            db.rollback()
