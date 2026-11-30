"""Base class for all SQLAlchemy models.

Tables (users, bus_lines, bus_stops, line_stops, interaction_events,
historical_baselines) are added in #5. Every model must inherit from Base and
be imported in app/db/models.py so Alembic can detect it.
"""

from sqlalchemy.orm import DeclarativeBase


class Base(DeclarativeBase):
    pass
