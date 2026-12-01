from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.core.errors import ApiError
from app.models.transit import BusLine, LineStop
from app.schemas.transit import (
    BusLineDetailResponse,
    BusLineListResponse,
    BusLineSummary,
    BusStopOnLine,
)


class TransitService:
    def get_lines(self, db: Session) -> BusLineListResponse:
        stmt = select(BusLine).order_by(BusLine.id.asc())
        lines = db.scalars(stmt).all()
        return BusLineListResponse(
            items=[BusLineSummary.model_validate(line) for line in lines]
        )

    def get_line_detail(self, db: Session, line_id: int) -> BusLineDetailResponse:
        stmt = (
            select(BusLine)
            .where(BusLine.id == line_id)
            .options(selectinload(BusLine.line_stops).selectinload(LineStop.stop))
        )
        line = db.scalar(stmt)
        if line is None:
            raise ApiError(
                status_code=404,
                code="NOT_FOUND",
                message=f"Bus line {line_id} not found.",
            )

        ordered_stops = sorted(line.line_stops, key=lambda ls: ls.sequence)
        return BusLineDetailResponse(
            id=line.id,
            code=line.code,
            name=line.name,
            stops=[
                BusStopOnLine(
                    id=ls.stop.id,
                    name=ls.stop.name,
                    sequence=ls.sequence,
                )
                for ls in ordered_stops
            ],
        )