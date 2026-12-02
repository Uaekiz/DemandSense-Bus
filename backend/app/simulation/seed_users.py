
"""Seed synthetic test users into the local PostgreSQL database."""

from sqlalchemy import func, select
from sqlalchemy.dialects.postgresql import insert

from app.db.models import User
from app.db.seed import hash_password
from app.db.session import SessionLocal, engine
from app.simulation.generator import generate_users


def seed_synthetic_users():
    """Insert 20 distinct users without creating duplicates."""

    # Prevent accidental execution against a remote database.
    if (
        engine.url.host not in ("localhost", "127.0.0.1")
        or engine.url.database != "demandsense"
    ):
        raise RuntimeError(
            "Synthetic user seeding is allowed only on "
            "the local demandsense database."
        )

    users = generate_users()
    inserted = 0

    with SessionLocal() as db:
        try:
            for user in users:
                stmt = (
                    insert(User)
                    .values(
                        email=user["email"],
                        display_name=user["display_name"],
                        role=user["role"],
                        password_hash=hash_password(
                            "SyntheticDemo1234!"
                        ),
                    )
                    .on_conflict_do_nothing(
                        index_elements=["email"]
                    )
                    .returning(User.id)
                )

                inserted_id = db.execute(stmt).scalar_one_or_none()

                if inserted_id is not None:
                    inserted += 1

            db.commit()

            synthetic_count = db.scalar(
                select(func.count(User.id)).where(
                    User.email.like(
                        "synthetic%@demandsense.local"
                    )
                )
            )

            total_count = db.scalar(
                select(func.count(User.id))
            )

        except Exception:
            db.rollback()
            raise

    print("=" * 50)
    print("DEMANDSENSE BUS - SYNTHETIC USER SEED")
    print("=" * 50)
    print(f"Generated users         : {len(users)}")
    print(f"Newly inserted users    : {inserted}")
    print(f"Total synthetic users   : {synthetic_count}")
    print(f"Total database users    : {total_count}")
    print("=" * 50)

    if synthetic_count != 20:
        raise RuntimeError(
            f"Expected 20 synthetic users, found {synthetic_count}"
        )

    print("PASS: Synthetic users seeded successfully")


if __name__ == "__main__":
    seed_synthetic_users()
