"""GET /lines/{line_id}/demand (#10, API_Contract.md v0.5 section 5)."""

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.session import get_db
from app.models.user import User
from app.schemas.demand import DemandResponse
from app.services.demand import DemandService

router = APIRouter(prefix="/lines", tags=["demand"])
demand_service = DemandService()


@router.get("/{line_id}/demand", response_model=DemandResponse)
def get_line_demand(
    line_id: int,
    db: Session = Depends(get_db),
    _current_user: User = Depends(get_current_user),
) -> DemandResponse:
    return demand_service.getLineDemand(db, line_id)
