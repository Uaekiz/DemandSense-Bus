"""Unit tests for the admin contract without a database or worker process."""

from dataclasses import replace
from datetime import datetime, timedelta, timezone
from uuid import UUID

import pytest
from pydantic import ValidationError

from app.core.errors import ApiError, error_body
from app.schemas.admin import AdminSimulationRequest
from app.schemas.demand import DemandResponse, DemandWindow
from app.schemas.event import EventResponse
from app.services import admin
from app.simulation.isolation import IsolationError
from app.simulation.runner import Fixture, SimulationFailed, SimulationResult

NOW = datetime(2026, 12, 13, 9, tzinfo=timezone.utc)


@pytest.fixture
def result():
    def snapshot(score, ratio, category):
        return DemandResponse(
            line_id=1, current_score=score, baseline_score=20, ratio=ratio,
            category=category, label="label", disclaimer="disclaimer",
            window=DemandWindow(start=NOW - timedelta(minutes=15), end=NOW),
            calculated_at=NOW,
        )

    return SimulationResult(
        before=snapshot(10, 0.5, "QUIETER"), after=snapshot(30, 1.5, "BUSIER"),
        events=tuple(
            EventResponse(event_id=400 + number, status="ACCEPTED", points=1, server_timestamp=NOW)
            for number in range(20)
        ),
        duplicate=EventResponse(
            event_id=None, status="SUPPRESSED_COOLDOWN", points=0, server_timestamp=NOW
        ),
    )


class FakeProvider:
    def __init__(self, outcome):
        self.outcome = outcome
        self.calls = []

    def execute(self, **kwargs):
        self.calls.append(kwargs)
        if isinstance(self.outcome, Exception):
            raise self.outcome
        return self.outcome


@pytest.mark.parametrize("scenario", ["quieter", "normal", "busier"])
@pytest.mark.parametrize("fixture", ["pdf", "markdown"])
def test_request_choices(scenario, fixture):
    assert AdminSimulationRequest(scenario=scenario, fixture=fixture).model_dump() == {
        "scenario": scenario, "fixture": fixture
    }


@pytest.mark.parametrize("change", [
    {"scenario": "invalid"}, {"fixture": "invalid"}, {"database_url": "secret"},
    {"redis_url": "secret"}, {"postgres_system_id": "secret"}, {"redis_run_id": "secret"},
    {"admin_password": "secret"}, {"jwt_secret": "secret"}, {"user_ids": [5]},
    {"points": 99}, {"status": "ACCEPTED"},
])
def test_invalid_request_cannot_dispatch(change):
    payload = {"scenario": "busier", "fixture": "pdf", **change}
    provider = FakeProvider(None)
    with pytest.raises(ValidationError):
        AdminSimulationRequest.model_validate(payload)
    with pytest.raises(ApiError) as exc:
        admin.AdminSimulationService(provider).run(payload)
    assert (exc.value.status_code, exc.value.code) == (422, "VALIDATION_ERROR")
    assert not provider.calls


def test_response_preserves_comparison_and_anonymizes_events(result):
    provider = FakeProvider(result)
    response = admin.AdminSimulationService(provider).run({"scenario": "busier", "fixture": "pdf"})
    assert provider.calls == [{"run_id": response.run_id, "scenario": "busier", "fixture": Fixture.PDF}]
    assert isinstance(response.run_id, UUID)
    assert (response.status, response.line_id, response.stop_id) == ("completed", 1, 101)
    assert (response.synthetic_user_pool_size, response.active_participant_count) == (20, 20)
    assert (response.baseline_score, response.baseline_slot) == (20, 48)
    assert (response.before.current_score, response.before.ratio, response.before.category) == (
        10, 0.5, "QUIETER"
    )
    assert (response.after.current_score, response.after.ratio, response.after.category) == (
        30, 1.5, "BUSIER"
    )
    assert [event.participant_no for event in response.accepted_events] == list(range(1, 21))
    assert all(event.points == 1 and event.status == "ACCEPTED" for event in response.accepted_events)
    [duplicate] = response.suppressed_events
    assert (duplicate.participant_no, duplicate.status, duplicate.points) == (
        1, "SUPPRESSED_COOLDOWN", 0
    )
    assert set(response.accepted_events[0].model_dump()) == {
        "participant_no", "status", "points", "server_timestamp",
    }


@pytest.mark.parametrize("failure, code, partial", [
    (IsolationError("internal secret"), "SIMULATION_ISOLATION_FAILED", True),
    (admin.SimulationWorkerUnavailable("internal secret"), "SIMULATION_WORKER_UNAVAILABLE", False),
    (SimulationFailed("internal secret", 2, 1, "internal secret"), "SIMULATION_FAILED", True),
    (SimulationFailed("internal secret", 0, 0, "internal secret"), "SIMULATION_FAILED", False),
    (RuntimeError("internal secret"), "SIMULATION_FAILED", True),
])
def test_error_contract_and_sensitive_data(failure, code, partial):
    provider = FakeProvider(failure)
    with pytest.raises(admin.AdminSimulationError) as exc:
        admin.AdminSimulationService(provider).run({"scenario": "busier", "fixture": "pdf"})
    error = exc.value
    assert (error.status_code, error.code, error.partial_result_possible) == (503, code, partial)
    assert error.run_id == provider.calls[0]["run_id"]
    assert len(provider.calls) == 1
    assert error.__cause__ is None
    body = error_body(error.code, error.message)
    assert "internal secret" not in str(body)
    if isinstance(failure, SimulationFailed):
        assert error.attempted_events == failure.attempted_events
        assert error.confirmed_events == failure.confirmed_events
        assert f"Attempts: {failure.attempted_events}" in str(body)


def test_unconfigured_service_rejects_dispatch():
    with pytest.raises(admin.AdminSimulationError, match="No simulation worker") as exc:
        admin.AdminSimulationService().run({"scenario": "normal", "fixture": "markdown"})
    assert exc.value.code == "SIMULATION_WORKER_UNAVAILABLE"


def test_incomplete_worker_result_is_not_success(result):
    provider = FakeProvider(replace(result, events=result.events[:-1]))
    with pytest.raises(admin.AdminSimulationError) as exc:
        admin.AdminSimulationService(provider).run({"scenario": "busier", "fixture": "pdf"})
    assert exc.value.code == "SIMULATION_FAILED"
    assert exc.value.partial_result_possible


def test_each_dispatch_uses_a_new_run_id(result):
    provider = FakeProvider(result)
    service = admin.AdminSimulationService(provider)
    request = {"scenario": "busier", "fixture": "pdf"}
    assert service.run(request).run_id != service.run(request).run_id


def test_worker_adapter_passes_only_runner_parameters(monkeypatch):
    def fake_runner(target, password, *, scenario, fixture):
        return target, password, scenario, fixture

    monkeypatch.setattr(admin, "run_simulation", fake_runner)
    target = object()
    assert admin.execute_on_worker(target, "test", scenario="normal", fixture=Fixture.MARKDOWN) == (
        target, "test", "normal", Fixture.MARKDOWN
    )
