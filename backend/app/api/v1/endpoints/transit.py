from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.api.deps import get_current_user
from app.db.session import get_db
from app.models.user import User
from app.schemas.transit import BusLineDetailResponse, BusLineListResponse
from app.services.transit import TransitService

router = APIRouter(prefix="/lines", tags=["transit"])
transit_service = TransitService()


@router.get("", response_model=BusLineListResponse)
def list_lines(
    db: Session = Depends(get_db),
    _current_user: User = Depends(get_current_user),
) -> BusLineListResponse:
    return transit_service.get_lines(db)


@router.get("/{line_id}", response_model=BusLineDetailResponse)
def get_line_detail(
    line_id: int,
    db: Session = Depends(get_db),
    _current_user: User = Depends(get_current_user),
) -> BusLineDetailResponse:
    return transit_service.get_line_detail(db, line_id)
