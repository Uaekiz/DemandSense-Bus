"""Import every model module here so Alembic autogenerate can see the tables.

Example (added in #5):
    from app.models.user import User  # noqa: F401
"""

from app.db.base import Base  # noqa: F401
