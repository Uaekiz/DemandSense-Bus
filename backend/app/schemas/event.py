"""Request/response bodies for POST /events (API_Contract.md v0.4, section 4)."""

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, Field

EventType = Literal["STOP_VIEW", "LINE_TRACKING"]
EventStatus = Literal["ACCEPTED", "NOT_ELIGIBLE", "SUPPRESSED_COOLDOWN"]


class EventRequest(BaseModel):
    """The client never sends user_id or a timestamp; extra fields are ignored (FR-02, FR-09).

    Wrong types or a negative dwell time -> 422 VALIDATION_ERROR.
    Valid JSON that breaks a business rule (e.g. STOP_VIEW without stop_id) -> 400 INVALID_EVENT,
    checked in EventService.
    """

    event_type: EventType
    line_id: int = Field(gt=0)
    stop_id: int | None = Field(default=None, gt=0)
    dwell_seconds: float | None = Field(default=None, ge=0, allow_inf_nan=False)


class EventResponse(BaseModel):
    event_id: int | None
    status: EventStatus
    points: int
    server_timestamp: datetime
    cooldown_until: datetime | None = None
    retry_after_seconds: int | None = None
