from sqlalchemy import CheckConstraint, Float, ForeignKey, Integer, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base


class HistoricalBaseline(Base):
    __tablename__ = "historical_baselines"
    __table_args__ = (
        UniqueConstraint("line_id", "slot_index", name="uq_historical_baselines_line_slot"),
        CheckConstraint(
            "slot_index >= 0 AND slot_index <= 95",
            name="ck_historical_baselines_slot_range",
        ),
        CheckConstraint(
            "baseline_score >= 0",
            name="ck_historical_baselines_score_nonneg",
        ),
    )

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    line_id: Mapped[int] = mapped_column(
        ForeignKey("bus_lines.id", ondelete="CASCADE"), nullable=False
    )
    slot_index: Mapped[int] = mapped_column(Integer, nullable=False)
    baseline_score: Mapped[float] = mapped_column(Float, nullable=False)

    line: Mapped["BusLine"] = relationship(back_populates="baselines")