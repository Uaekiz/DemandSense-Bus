"""Request and response models for the admin simulation service."""

from datetime import datetime
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field

from app.schemas.demand import DemandCategory

ScenarioName = Literal["quieter", "normal", "busier"]
FixtureProfile = Literal["pdf", "markdown"]


class AdminSimulationRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)

    scenario: ScenarioName
    fixture: FixtureProfile


class SimulationDemandSnapshot(BaseModel):
    current_score: int = Field(ge=0)
    ratio: float = Field(ge=0, allow_inf_nan=False)
    category: DemandCategory
    calculated_at: datetime


class SimulationEventOutcome(BaseModel):
    participant_no: int = Field(ge=1)
    status: Literal["ACCEPTED", "SUPPRESSED_COOLDOWN"]
    points: int = Field(ge=0)
    server_timestamp: datetime


class AdminSimulationResponse(BaseModel):
    run_id: UUID
    status: Literal["completed"] = "completed"
    scenario: ScenarioName
    fixture: FixtureProfile
    line_id: int
    stop_id: int
    synthetic_user_pool_size: int
    active_participant_count: int
    baseline_score: float = Field(gt=0, allow_inf_nan=False)
    baseline_slot: int = Field(ge=0, le=95)
    before: SimulationDemandSnapshot
    after: SimulationDemandSnapshot
    accepted_events: list[SimulationEventOutcome]
    suppressed_events: list[SimulationEventOutcome]
