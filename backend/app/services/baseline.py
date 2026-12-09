from dataclasses import dataclass
from datetime import datetime
from decimal import Decimal
from typing import Literal
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models.baseline import HistoricalBaseline


DemandCategory = Literal["QUIETER", "NORMAL", "BUSIER", "INSUFFICIENT_DATA"]


@dataclass(frozen=True)
class DemandComparison:
    category: DemandCategory
    ratio: float | None


@dataclass(frozen=True)
class DemandEvaluation(DemandComparison):
    baseline_score: float | None


class BaselineEvaluator:
    @classmethod
    def evaluateDemand(
        cls, db: Session, *, line_id: int, current_score: int, instant: datetime
    ) -> DemandEvaluation:
        """Compare an aggregated score with the baseline for the line and local slot."""
        slot = cls.slot_index(instant)
        baseline_score = db.scalar(
            select(HistoricalBaseline.baseline_score).where(
                HistoricalBaseline.line_id == line_id,
                HistoricalBaseline.slot_index == slot,
            )
        )
        comparison = cls.compareScores(current_score, baseline_score)
        return DemandEvaluation(
            category=comparison.category,
            ratio=comparison.ratio,
            baseline_score=baseline_score if comparison.ratio is not None else None,
        )

    @staticmethod
    def slot_index(instant: datetime) -> int:
        """Find the baseline's quarter-hour index in Istanbul local time."""
        if instant.utcoffset() is None:
            raise ValueError("Baseline lookup requires a timezone-aware timestamp")
        local = instant.astimezone(ZoneInfo("Europe/Istanbul"))
        return local.hour * 4 + local.minute // 15

    @staticmethod
    def calculateRatio(
        current_score: int, baseline_score: Decimal | float | int | None
    ) -> Decimal | None:
        """Return the unrounded ratio when the baseline is usable."""
        if baseline_score is None:
            return None

        baseline = Decimal(str(baseline_score))
        if not baseline.is_finite() or baseline <= 0:
            return None
        return Decimal(current_score) / baseline

    @classmethod
    def compareScores(
        cls, current_score: int, baseline_score: Decimal | float | int | None
    ) -> DemandComparison:
        """Classify accepted points against the selected line and slot baseline."""
        ratio = cls.calculateRatio(current_score, baseline_score)
        if ratio is None:
            return DemandComparison("INSUFFICIENT_DATA", None)

        category: DemandCategory = "NORMAL"
        if ratio < Decimal("0.80"):
            category = "QUIETER"
        elif ratio > Decimal("1.20"):
            category = "BUSIER"

        return DemandComparison(category, float(ratio))
