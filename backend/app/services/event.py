"""EventService from the class diagram (3.3): ingestEvent(event) and saveEvent(event). (#7)

Flow (3.4.2 sequence diagram, contract v0.4 section 4):
1. Validate line/stop (404 / 400) before touching Redis.
2. Set server_timestamp (FR-09).
3. ScoringEngine.calculatePoints -> eligible points (0, 1 or 3).
4. 0 -> NOT_ELIGIBLE, saved with 0 points, cooldown untouched.
5. Otherwise CooldownManager.setCooldown (atomic, per user+line, max 3 points / 15 min):
   points > 0 -> ACCEPTED, saved with the awarded delta (1, 2 or 3)
   points = 0 -> SUPPRESSED_COOLDOWN, not saved, retry_after_seconds returned
   Redis down -> 503 COOLDOWN_UNAVAILABLE (raised by CooldownManager, nothing saved)
6. If saving fails after the cooldown was set, the cooldown is released again and the
   API returns 503 EVENT_NOT_SAVED, so a retry is scored normally instead of suppressed.
"""

import logging
from datetime import datetime, timedelta, timezone

from redis import Redis
from redis.exceptions import RedisError
from sqlalchemy import select
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.models.event import InteractionEvent
from app.models.transit import BusLine, BusStop, LineStop
from app.schemas.event import EventRequest, EventResponse
from app.services.cooldown import COOLDOWN_SECONDS, CooldownManager
from app.services.scoring import ScoringEngine

logger = logging.getLogger(__name__)


def _not_saved_error() -> ApiError:
    return ApiError(503, "EVENT_NOT_SAVED", "The event could not be saved. Please retry.")


class EventService:
    def ingestEvent(
        self, db: Session, redis: Redis, *, user_id: int, event: EventRequest
    ) -> EventResponse:
        self._validate(db, event)

        server_timestamp = datetime.now(timezone.utc)
        eligible_points = ScoringEngine.calculatePoints(event.event_type, event.dwell_seconds)

        if eligible_points == 0:
            try:
                event_id = self.saveEvent(db, user_id, event, "NOT_ELIGIBLE", 0, server_timestamp)
            except SQLAlchemyError as exc:
                raise _not_saved_error() from exc
            return EventResponse(
                event_id=event_id,
                status="NOT_ELIGIBLE",
                points=0,
                server_timestamp=server_timestamp,
            )

        cooldown = CooldownManager(redis)
        result = cooldown.setCooldown(
            user_id=user_id, line_id=event.line_id, eligible_points=eligible_points
        )

        if result.points > 0:
            try:
                event_id = self.saveEvent(
                    db, user_id, event, "ACCEPTED", result.points, server_timestamp
                )
            except SQLAlchemyError as exc:
                # Only reached if the row was NOT committed (see saveEvent), so releasing
                # the cooldown can never let the same points be counted twice.
                self._release(cooldown, user_id, event.line_id, result.points)
                raise _not_saved_error() from exc
            return EventResponse(
                event_id=event_id,
                status="ACCEPTED",
                points=result.points,
                server_timestamp=server_timestamp,
                cooldown_until=server_timestamp + timedelta(seconds=COOLDOWN_SECONDS),
            )

        return EventResponse(
            event_id=None,
            status="SUPPRESSED_COOLDOWN",
            points=0,
            server_timestamp=server_timestamp,
            # At least 1 second, so the client never gets "retry after 0".
            retry_after_seconds=max(result.retry_after_seconds or 1, 1),
        )

    def saveEvent(
        self,
        db: Session,
        user_id: int,
        event: EventRequest,
        status: str,
        points: int,
        server_timestamp: datetime,
    ) -> int:
        """Insert the event and return its id.

        The id is read after flush() and before commit(); nothing touches the database after
        commit(). So an exception here always means the row was not stored (review on #40:
        a refresh() failure after a successful commit must not release the cooldown).
        """
        row = InteractionEvent(
            user_id=user_id,
            line_id=event.line_id,
            stop_id=event.stop_id,
            event_type=event.event_type,
            dwell_seconds=event.dwell_seconds,
            status=status,
            points=points,
            server_timestamp=server_timestamp,
        )
        try:
            db.add(row)
            db.flush()
            event_id = row.id
            db.commit()
        except SQLAlchemyError:
            db.rollback()
            raise
        return event_id

    @staticmethod
    def _release(cooldown: CooldownManager, user_id: int, line_id: int, points: int) -> None:
        try:
            released = cooldown.releaseCooldown(
                user_id=user_id, line_id=line_id, awarded_points=points
            )
            if not released:
                # A concurrent request already built on this award (e.g. +1 then +2).
                # The key is left as is: the cap is never exceeded; at worst the user
                # contributes fewer points until the window ends.
                logger.warning(
                    "Cooldown not released for user %s line %s: value changed by a "
                    "concurrent request",
                    user_id,
                    line_id,
                )
        except RedisError:
            # Nothing more we can do; the key still expires after at most 900 s.
            logger.exception("Could not release cooldown after a failed save")

    @staticmethod
    def _validate(db: Session, event: EventRequest) -> None:
        if db.get(BusLine, event.line_id) is None:
            raise ApiError(404, "NOT_FOUND", f"Line {event.line_id} does not exist.")

        if event.event_type == "LINE_TRACKING":
            if event.stop_id is not None or event.dwell_seconds is not None:
                raise ApiError(
                    400, "INVALID_EVENT", "LINE_TRACKING must not include stop_id or dwell_seconds."
                )
            return

        # STOP_VIEW
        if event.stop_id is None:
            raise ApiError(400, "INVALID_EVENT", "stop_id is required for STOP_VIEW.")
        if event.dwell_seconds is None:
            raise ApiError(400, "INVALID_EVENT", "dwell_seconds is required for STOP_VIEW.")
        if db.get(BusStop, event.stop_id) is None:
            raise ApiError(404, "NOT_FOUND", f"Stop {event.stop_id} does not exist.")

        on_line = db.scalar(
            select(LineStop.stop_id).where(
                LineStop.line_id == event.line_id, LineStop.stop_id == event.stop_id
            )
        )
        if on_line is None:
            raise ApiError(
                400,
                "INVALID_EVENT",
                f"Stop {event.stop_id} does not belong to line {event.line_id}.",
            )
