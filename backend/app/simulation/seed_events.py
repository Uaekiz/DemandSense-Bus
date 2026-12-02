
"""Persist synthetic STOP_VIEW events in the local PostgreSQL database.

Run from backend:
    python -m app.simulation.seed_events

This script is for local testing only.
It does not call the API or Redis cooldown service.
"""

from datetime import datetime, timedelta, timezone

from sqlalchemy import func, select

from app.db.models import (
    HistoricalBaseline,
    InteractionEvent,
    User,
)
from app.db.session import SessionLocal, engine
from app.services.baseline import BaselineEvaluator
from app.simulation.generator import generate_scenario


LINE_ID = 1
STOP_ID = 101
WINDOW_SECONDS = 900


def seed_synthetic_events():
    """Insert synthetic events without duplicating recent interactions."""

    # Safety: allow writing only to the local project database.
    if (
        engine.url.host not in ("localhost", "127.0.0.1")
        or engine.url.database != "demandsense"
    ):
        raise RuntimeError(
            "This script can only run against the local "
            "demandsense database."
        )

    reference_time = datetime.now(timezone.utc)
    window_start = reference_time - timedelta(
        seconds=WINDOW_SECONDS
    )

    # Generate 20 eligible STOP_VIEW events.
    scenario = generate_scenario(
        scenario="busier",
        seed=42,
        reference_time=reference_time,
    )

    generated_events = scenario["events"]
    emails = [event["user_email"] for event in generated_events]

    inserted = 0
    skipped = 0

    with SessionLocal() as db:
        try:
            users = db.scalars(
                select(User).where(User.email.in_(emails))
            ).all()

            user_ids = {
                user.email: user.id
                for user in users
            }

            if len(user_ids) != 20:
                raise RuntimeError(
                    "Expected 20 synthetic users in PostgreSQL. "
                    "Run python -m app.simulation.seed_users first."
                )

            for event in generated_events:
                user_id = user_ids[event["user_email"]]

                # Prevent duplicate scored events for the same
                # user and stop during the active 900s window.
                existing_event = db.scalar(
                    select(InteractionEvent.id)
                    .where(
                        InteractionEvent.user_id == user_id,
                        InteractionEvent.line_id == LINE_ID,
                        InteractionEvent.stop_id == STOP_ID,
                        InteractionEvent.status == "ACCEPTED",
                        InteractionEvent.server_timestamp >= window_start,
                        InteractionEvent.server_timestamp <= reference_time,
                    )
                    .limit(1)
                )

                if existing_event is not None:
                    skipped += 1
                    continue

                db.add(
                    InteractionEvent(
                        user_id=user_id,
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
                )

                inserted += 1

            db.commit()

            # Read the actual accepted activity from PostgreSQL.
            current_score = db.scalar(
                select(
                    func.coalesce(
                        func.sum(InteractionEvent.points),
                        0,
                    )
                ).where(
                    InteractionEvent.line_id == LINE_ID,
                    InteractionEvent.status == "ACCEPTED",
                    InteractionEvent.server_timestamp >= window_start,
                    InteractionEvent.server_timestamp <= reference_time,
                )
            )

            slot = BaselineEvaluator.slot_index(reference_time)

            baseline_score = db.scalar(
                select(HistoricalBaseline.baseline_score)
                .where(
                    HistoricalBaseline.line_id == LINE_ID,
                    HistoricalBaseline.slot_index == slot,
                )
            )

            comparison = BaselineEvaluator.compareScores(
                current_score=int(current_score),
                baseline_score=baseline_score,
            )

            total_events = db.scalar(
                select(func.count(InteractionEvent.id))
            )

        except Exception:
            db.rollback()
            raise

    print("=" * 55)
    print("DEMANDSENSE BUS - POSTGRESQL EVENT SIMULATION")
    print("=" * 55)
    print(f"Scenario                 : BUSIER")
    print(f"Generated events         : {len(generated_events)}")
    print(f"Newly inserted events    : {inserted}")
    print(f"Skipped recent events    : {skipped}")
    print(f"Total database events    : {total_events}")
    print(f"Current 15-minute score  : {current_score}")
    print(f"Historical baseline      : {baseline_score}")
    print(f"Demand category          : {comparison.category}")
    print("=" * 55)

    print("PASS: Synthetic event persistence completed")


if __name__ == "__main__":
    seed_synthetic_events()
