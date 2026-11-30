from dataclasses import dataclass
from datetime import datetime
from decimal import Decimal
from typing import Literal
from zoneinfo import ZoneInfo


DemandCategory = Literal["QUIETER", "NORMAL", "BUSIER", "INSUFFICIENT_DATA"]


@dataclass(frozen=True)
class DemandComparison:
    category: DemandCategory
    ratio: float | None


class BaselineEvaluator:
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
