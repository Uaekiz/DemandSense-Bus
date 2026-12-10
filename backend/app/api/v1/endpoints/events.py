"""POST /events (#7, API_Contract.md v0.4 section 4)."""

from fastapi import APIRouter, Depends
from redis import Redis
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.core.rate_limit import enforce_event_rate_limit
from app.core.redis_client import get_redis
from app.db.session import get_db
from app.models.user import User
from app.schemas.event import EventRequest, EventResponse
from app.services.event import EventService

router = APIRouter(prefix="/events", tags=["events"])
event_service = EventService()


@router.post("", response_model=EventResponse, dependencies=[Depends(enforce_event_rate_limit)])
def ingest_event(
    body: EventRequest,
    current_user: User = Depends(get_current_user),
    db: Session = Depends(get_db),
    redis: Redis = Depends(get_redis),
) -> EventResponse:
    return event_service.ingestEvent(db, redis, user_id=current_user.id, event=body)
