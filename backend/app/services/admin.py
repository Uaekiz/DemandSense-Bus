"""Admin simulation orchestration. Provisioning and execution belong to the worker."""

from collections.abc import Mapping
from typing import Protocol
from uuid import UUID, uuid4

from pydantic import ValidationError

from app.core.errors import ApiError
from app.schemas.admin import (
    AdminSimulationRequest,
    AdminSimulationResponse,
    ScenarioName,
    SimulationDemandSnapshot,
    SimulationEventOutcome,
)
from app.schemas.demand import DemandResponse
from app.schemas.event import EventResponse
from app.services.baseline import BaselineEvaluator
from app.simulation.generator import LINE_ID, SCENARIOS, STOP_ID, USER_COUNT
from app.simulation.isolation import IsolationError, SimulationTarget
from app.simulation.runner import Fixture, SimulationFailed, SimulationResult, run_simulation


class SimulationWorkerUnavailable(RuntimeError):
    """The provider cannot acquire or reach a ready worker before dispatch."""


class SimulationWorkerProvider(Protocol):
    """Trusted boundary between the application and isolated worker.

    Allocate a fresh fixture exclusively for each run ID. Reject duplicate
    dispatches, and retire the fixture after dispatch, including unknown outcomes.
    Resolve connection settings and credentials on the worker side only.
    Do not retry a dispatched run. Propagate runner failure counts when available.
    """

    def execute(
        self, *, run_id: UUID, scenario: ScenarioName, fixture: Fixture
    ) -> SimulationResult: ...


def execute_on_worker(
    target: SimulationTarget, admin_password: str, *, scenario: ScenarioName, fixture: Fixture
) -> SimulationResult:
    """Worker-side adapter. The trusted launcher supplies the target and password."""
    return run_simulation(target, admin_password, scenario=scenario, fixture=fixture)


class AdminSimulationError(ApiError):
    """Preserve safe execution evidence for future endpoint integration."""

    def __init__(
        self, code: str, message: str, *, run_id: UUID,
        partial_result_possible: bool = False,
        attempted_events: int | None = None, confirmed_events: int | None = None,
    ):
        if partial_result_possible:
            message += " Isolated events may have been committed. Use a fresh fixture."
        if attempted_events is not None and confirmed_events is not None:
            message += f" Attempts: {attempted_events}. Confirmed outcomes: {confirmed_events}."
        super().__init__(503, code, message)
        self.run_id = run_id
        self.partial_result_possible = partial_result_possible
        self.attempted_events = attempted_events
        self.confirmed_events = confirmed_events


class AdminSimulationService:
    def __init__(self, provider: SimulationWorkerProvider | None = None):
        self._provider = provider

    def run(
        self, request: AdminSimulationRequest | Mapping[str, object]
    ) -> AdminSimulationResponse:
        try:
            payload = request.model_dump() if isinstance(request, AdminSimulationRequest) else request
            request = AdminSimulationRequest.model_validate(payload)
        except ValidationError:
            raise ApiError(422, "VALIDATION_ERROR", "Invalid simulation request.") from None

        run_id = uuid4()
        fixture = Fixture[request.fixture.upper()]
        if self._provider is None:
            raise AdminSimulationError(
                "SIMULATION_WORKER_UNAVAILABLE", "No simulation worker is available.", run_id=run_id
            )
        try:
            result = self._provider.execute(run_id=run_id, scenario=request.scenario, fixture=fixture)
            return _response(run_id, request, result)
        except SimulationWorkerUnavailable:
            raise AdminSimulationError(
                "SIMULATION_WORKER_UNAVAILABLE", "No simulation worker is available.", run_id=run_id
            ) from None
        except IsolationError:
            raise AdminSimulationError(
                "SIMULATION_ISOLATION_FAILED", "Simulation isolation could not be verified.",
                run_id=run_id, partial_result_possible=True,
            ) from None
        except SimulationFailed as exc:
            raise AdminSimulationError(
                "SIMULATION_FAILED", "The worker did not complete the simulation.",
                run_id=run_id, partial_result_possible=exc.partial_result_possible,
                attempted_events=exc.attempted_events, confirmed_events=exc.confirmed_events,
            ) from None
        except Exception:
            # The dispatch may have reached the worker even when its response was lost.
            raise AdminSimulationError(
                "SIMULATION_FAILED", "The worker result could not be validated.",
                run_id=run_id, partial_result_possible=True,
            ) from None


def _snapshot(result: DemandResponse) -> SimulationDemandSnapshot:
    return SimulationDemandSnapshot(
        current_score=result.current_score, ratio=result.ratio, category=result.category,
        calculated_at=result.calculated_at,
    )


def _outcome(event: EventResponse, participant_no: int) -> SimulationEventOutcome:
    return SimulationEventOutcome(
        participant_no=participant_no, status=event.status, points=event.points,
        server_timestamp=event.server_timestamp,
    )


def _response(
    run_id: UUID, request: AdminSimulationRequest, result: SimulationResult
) -> AdminSimulationResponse:
    before, after = result.before, result.after
    slot = BaselineEvaluator.slot_index(before.calculated_at)
    if (
        before.line_id != LINE_ID or after.line_id != LINE_ID
        or before.baseline_score != after.baseline_score
        or slot != BaselineEvaluator.slot_index(after.calculated_at)
        or len(result.events) != SCENARIOS[request.scenario]
        or any(event.status != "ACCEPTED" for event in result.events)
        or result.duplicate.status != "SUPPRESSED_COOLDOWN"
        or result.duplicate.points != 0
    ):
        raise ValueError("Inconsistent simulation result.")
    return AdminSimulationResponse(
        run_id=run_id, scenario=request.scenario, fixture=request.fixture,
        line_id=LINE_ID, stop_id=STOP_ID, synthetic_user_pool_size=USER_COUNT,
        active_participant_count=len(result.events), baseline_score=before.baseline_score,
        baseline_slot=slot, before=_snapshot(before), after=_snapshot(after),
        accepted_events=[_outcome(event, number) for number, event in enumerate(result.events, 1)],
        # The runner resubmits the first scenario participant to demonstrate suppression.
        suppressed_events=[_outcome(result.duplicate, 1)],
    )
