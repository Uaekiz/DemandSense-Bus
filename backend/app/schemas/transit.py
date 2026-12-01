from pydantic import BaseModel, ConfigDict


class BusLineSummary(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    code: str
    name: str


class BusLineListResponse(BaseModel):
    items: list[BusLineSummary]


class BusStopOnLine(BaseModel):
    id: int
    name: str
    sequence: int


class BusLineDetailResponse(BaseModel):
    id: int
    code: str
    name: str
    stops: list[BusStopOnLine]