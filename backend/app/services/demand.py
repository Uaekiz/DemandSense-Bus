"""Demand result for a line (#10, API_Contract.md v0.5 section 5, sequence diagram 3.4.3).

Flow:
1. Unknown line -> 404 NOT_FOUND.
2. current_score = sum of ACCEPTED points on the line in the last 15 minutes (all users).
3. BaselineEvaluator.evaluateDemand compares it with the baseline of the same line and
   Europe/Istanbul 15-minute slot: QUIETER < 0.80 <= NORMAL <= 1.20 < BUSIER,
   INSUFFICIENT_DATA when the baseline is missing or 0 (ratio and baseline_score null).
"""

from datetime import datetime, timedelta, timezone

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.models.event import InteractionEvent
from app.models.transit import BusLine
from app.schemas.demand import DemandResponse, DemandWindow
from app.services.baseline import BaselineEvaluator

WINDOW_SECONDS = 900  # same 15 minutes as the cooldown and the baseline slots

LABELS = {
    "QUIETER": "Quieter than usual",
    "NORMAL": "Normal",
    "BUSIER": "Busier than usual",
    "INSUFFICIENT_DATA": "Insufficient reference data",
}

DISCLAIMER = "Estimated from in-app interest. Not a passenger count or vehicle occupancy."


def _utcnow() -> datetime:
    """Current time; tests replace this to get a fixed window."""
    return datetime.now(timezone.utc)


class DemandService:
    def getLineDemand(self, db: Session, line_id: int) -> DemandResponse:
        if db.get(BusLine, line_id) is None:
            raise ApiError(404, "NOT_FOUND", f"Bus line {line_id} not found.")

        end = _utcnow()
        start = end - timedelta(seconds=WINDOW_SECONDS)
        current_score = self.aggregateScore(db, line_id=line_id, start=start, end=end)

        evaluation = BaselineEvaluator.evaluateDemand(
            db, line_id=line_id, current_score=current_score, instant=end
        )
        ratio = None if evaluation.ratio is None else round(evaluation.ratio, 2)
        baseline = None if evaluation.baseline_score is None else float(evaluation.baseline_score)

        return DemandResponse(
            line_id=line_id,
            category=evaluation.category,
            label=LABELS[evaluation.category],
            current_score=current_score,
            baseline_score=baseline,
            ratio=ratio,
            window=DemandWindow(start=start, end=end),
            calculated_at=end,
            disclaimer=DISCLAIMER,
        )

    @staticmethod
    def aggregateScore(db: Session, *, line_id: int, start: datetime, end: datetime) -> int:
        """Sum of ACCEPTED points with start < server_timestamp <= end.

        The start is exclusive: an award at exactly `start` already expired its 900 s
        cooldown, so the same user may have scored again inside the window. Excluding it
        keeps one user's contribution in any window at most 3 points.
        """
        total = db.scalar(
            select(func.coalesce(func.sum(InteractionEvent.points), 0)).where(
                InteractionEvent.line_id == line_id,
                InteractionEvent.status == "ACCEPTED",
                InteractionEvent.server_timestamp > start,
                InteractionEvent.server_timestamp <= end,
            )
        )
        return int(total)
