"""Response body for GET /lines/{line_id}/demand (API_Contract.md v0.5, section 5)."""

from datetime import datetime
from typing import Literal

from pydantic import BaseModel

DemandCategory = Literal["QUIETER", "NORMAL", "BUSIER", "INSUFFICIENT_DATA"]


class DemandWindow(BaseModel):
    start: datetime
    end: datetime


class DemandResponse(BaseModel):
    line_id: int
    category: DemandCategory
    label: str
    current_score: int
    baseline_score: float | None
    ratio: float | None
    window: DemandWindow
    calculated_at: datetime
    disclaimer: str
