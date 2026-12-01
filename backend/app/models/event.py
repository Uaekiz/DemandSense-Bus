from datetime import datetime

from sqlalchemy import CheckConstraint, DateTime, Float, ForeignKey, Index, Integer, String, func
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base


class InteractionEvent(Base):
    __tablename__ = "interaction_events"
    __table_args__ = (
        CheckConstraint(
            "event_type IN ('STOP_VIEW', 'LINE_TRACKING')",
            name="ck_interaction_events_event_type",
        ),
        CheckConstraint(
            "status IN ('ACCEPTED', 'NOT_ELIGIBLE')",
            name="ck_interaction_events_status",
        ),
        CheckConstraint("points >= 0", name="ck_interaction_events_points_nonneg"),
        CheckConstraint(
            "dwell_seconds IS NULL OR dwell_seconds >= 0",
            name="ck_interaction_events_dwell_nonneg",
        ),
        Index(
            "ix_interaction_events_line_status_ts",
            "line_id",
            "status",
            "server_timestamp",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(
        ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    line_id: Mapped[int] = mapped_column(
        ForeignKey("bus_lines.id", ondelete="CASCADE"), nullable=False, index=True
    )
    stop_id: Mapped[int | None] = mapped_column(
        ForeignKey("bus_stops.id", ondelete="SET NULL"), nullable=True
    )
    event_type: Mapped[str] = mapped_column(String(32), nullable=False)
    dwell_seconds: Mapped[float | None] = mapped_column(Float, nullable=True)
    status: Mapped[str] = mapped_column(String(32), nullable=False)
    points: Mapped[int] = mapped_column(Integer, nullable=False)
    server_timestamp: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )

    user: Mapped["User"] = relationship(back_populates="events")
    line: Mapped["BusLine"] = relationship(back_populates="events")
    stop: Mapped["BusStop | None"] = relationship(back_populates="events")