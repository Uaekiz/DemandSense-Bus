"""Import every model module here so Alembic autogenerate can see the tables."""

from app.db.base import Base  # noqa: F401
from app.models.baseline import HistoricalBaseline  # noqa: F401
from app.models.event import InteractionEvent  # noqa: F401
from app.models.transit import BusLine, BusStop, LineStop  # noqa: F401
from app.models.user import User  # noqa: F401