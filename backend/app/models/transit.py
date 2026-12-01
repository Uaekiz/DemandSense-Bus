from sqlalchemy import CheckConstraint, ForeignKey, Integer, String, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base


class BusLine(Base):
    __tablename__ = "bus_lines"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    code: Mapped[str] = mapped_column(String(32), unique=True, nullable=False, index=True)
    name: Mapped[str] = mapped_column(String(150), nullable=False)

    line_stops: Mapped[list["LineStop"]] = relationship(
        back_populates="line",
        order_by="LineStop.sequence",
        cascade="all, delete-orphan",
    )
    baselines: Mapped[list["HistoricalBaseline"]] = relationship(
        back_populates="line", cascade="all, delete-orphan"
    )
    events: Mapped[list["InteractionEvent"]] = relationship(
        back_populates="line", cascade="all, delete-orphan"
    )


class BusStop(Base):
    __tablename__ = "bus_stops"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    name: Mapped[str] = mapped_column(String(150), nullable=False)

    line_stops: Mapped[list["LineStop"]] = relationship(
        back_populates="stop", cascade="all, delete-orphan"
    )
    events: Mapped[list["InteractionEvent"]] = relationship(back_populates="stop")


class LineStop(Base):
    __tablename__ = "line_stops"
    __table_args__ = (
        UniqueConstraint("line_id", "sequence", name="uq_line_stops_line_sequence"),
        CheckConstraint("sequence >= 1", name="ck_line_stops_sequence_positive"),
    )

    line_id: Mapped[int] = mapped_column(
        ForeignKey("bus_lines.id", ondelete="CASCADE"), primary_key=True
    )
    stop_id: Mapped[int] = mapped_column(
        ForeignKey("bus_stops.id", ondelete="CASCADE"), primary_key=True
    )
    sequence: Mapped[int] = mapped_column(Integer, nullable=False)

    line: Mapped["BusLine"] = relationship(back_populates="line_stops")
    stop: Mapped["BusStop"] = relationship(back_populates="line_stops")