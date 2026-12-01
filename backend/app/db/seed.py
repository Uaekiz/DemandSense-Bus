"""Idempotent seed script for DemandSense Bus pilot data.

Run from the backend folder:
    python -m app.db.seed
"""

import bcrypt
from sqlalchemy import text
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from app.db.models import BusLine, BusStop, HistoricalBaseline, LineStop, User
from app.db.session import SessionLocal

PILOT_LINES = [
    {"id": 1, "code": "19K", "name": "Kampüs / Merkez"},
]

PILOT_STOPS = [
    {"id": 100, "name": "Esentepe Kampüs Son Durak"},
    {"id": 101, "name": "Mühendislik Fakültesi Durağı"},
    {"id": 102, "name": "Serdivan Belediyesi"},
    {"id": 103, "name": "Kent Meydanı"},
    {"id": 104, "name": "Sakarya Park"},
]

PILOT_LINE_STOPS = [
    {"line_id": 1, "stop_id": 100, "sequence": 1},
    {"line_id": 1, "stop_id": 101, "sequence": 2},
    {"line_id": 1, "stop_id": 102, "sequence": 3},
    {"line_id": 1, "stop_id": 103, "sequence": 4},
    {"line_id": 1, "stop_id": 104, "sequence": 5},
]

DEMO_USERS = [
    {
        "id": 1,
        "email": "demo@demandsense.local",
        "password": "Demo1234!",
        "display_name": "Demo User",
        "role": "user",
    },
    {
        "id": 2,
        "email": "admin@demandsense.local",
        "password": "Admin1234!",
        "display_name": "Admin User",
        "role": "admin",
    },
]

DEFAULT_BASELINE_SCORE = 10.0


def hash_password(plain_password: str) -> str:
    return bcrypt.hashpw(plain_password.encode("utf-8"), bcrypt.gensalt()).decode("utf-8")


def _sync_sequences(db: Session) -> None:
    """Keep PostgreSQL serial sequences ahead of explicitly inserted IDs."""
    for table in ("users", "bus_lines", "bus_stops", "historical_baselines"):
        db.execute(
            text(
                f"SELECT setval(pg_get_serial_sequence('{table}', 'id'), "
                f"COALESCE((SELECT MAX(id) FROM {table}), 1), true)"
            )
        )


def seed_all(db: Session) -> None:
    # 1. Pilot bus lines
    for line in PILOT_LINES:
        stmt = insert(BusLine).values(**line).on_conflict_do_nothing(index_elements=["id"])
        db.execute(stmt)

    # 2. Pilot bus stops
    for stop in PILOT_STOPS:
        stmt = insert(BusStop).values(**stop).on_conflict_do_nothing(index_elements=["id"])
        db.execute(stmt)

    # 3. Line-stop order mapping
    for link in PILOT_LINE_STOPS:
        stmt = (
            insert(LineStop)
            .values(**link)
            .on_conflict_do_nothing(index_elements=["line_id", "stop_id"])
        )
        db.execute(stmt)

    # 4. Demo & Admin accounts
    for user in DEMO_USERS:
        stmt = (
            insert(User)
            .values(
                id=user["id"],
                email=user["email"],
                password_hash=hash_password(user["password"]),
                display_name=user["display_name"],
                role=user["role"],
            )
            .on_conflict_do_nothing(index_elements=["email"])
        )
        db.execute(stmt)

    # 5. Historical baseline reference scores for line 1 (slots 0..95)
    baseline_rows = [
        {"line_id": 1, "slot_index": slot, "baseline_score": DEFAULT_BASELINE_SCORE}
        for slot in range(96)
    ]
    stmt = (
        insert(HistoricalBaseline)
        .values(baseline_rows)
        .on_conflict_do_nothing(index_elements=["line_id", "slot_index"])
    )
    db.execute(stmt)

    _sync_sequences(db)
    db.commit()


def main() -> None:
    with SessionLocal() as db:
        seed_all(db)
    print("Seed completed: pilot line 19K, stops 100-104, demo/admin users, and 96 baseline slots.")


if __name__ == "__main__":
    main()