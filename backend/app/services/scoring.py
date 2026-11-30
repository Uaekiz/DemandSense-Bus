from math import inf
from typing import Literal


class ScoringEngine:
    @staticmethod
    def calculatePoints(
        event_type: Literal["STOP_VIEW", "LINE_TRACKING"],
        dwell_seconds: float | None = None,
    ) -> int:
        """Calculate the points an event is eligible for before cooldown."""
        if event_type == "LINE_TRACKING":
            return 3
        if event_type != "STOP_VIEW":
            raise ValueError(f"Unsupported event type: {event_type}")
        if dwell_seconds is None or not 0 <= dwell_seconds < inf:
            raise ValueError("STOP_VIEW requires a finite, non-negative dwell time")
        return 1 if dwell_seconds >= 3.0 else 0
