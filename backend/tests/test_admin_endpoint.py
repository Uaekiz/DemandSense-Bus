"""HTTP contract tests using real JWT and role dependencies with no live services."""

from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient
from redis.exceptions import ConnectionError as RedisConnectionError

from app.api.v1.endpoints import admin
from app.core.security import create_access_token
from app.db.session import get_db
from app.main import app
from app.models.user import User
from app.schemas.demand import DemandResponse, DemandWindow
from app.schemas.event import EventResponse
from app.simulation.isolation import IsolationError
from app.simulation.runner import Fixture, SimulationFailed, SimulationResult

URL = "/api/v1/admin/scenarios/busier/run"
BODY = {"scenario": "busier", "fixture": "pdf"}
NOW = datetime(2026, 12, 13, 9, tzinfo=timezone.utc)


def _token(user_id=1, role="admin", now=None):
    return {"Authorization": "Bearer " + create_access_token(user_id, role, now=now)}


def _result():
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
            EventResponse(event_id=400 + i, status="ACCEPTED", points=1, server_timestamp=NOW)
            for i in range(20)
        ),
        duplicate=EventResponse(
            event_id=None, status="SUPPRESSED_COOLDOWN", points=0, server_timestamp=NOW
        ),
    )


class FakeProvider:
    def __init__(self):
        self.calls = []
        self.failure = None

    def execute(self, **kwargs):
        self.calls.append(kwargs)
        if self.failure is not None:
            raise self.failure
        return _result()


class FakeRedis:
    def __init__(self):
        self.calls = []
        self.failure = False

    def eval(self, script, numkeys, key, window):
        self.calls.append((script, numkeys, key, window))
        if self.failure:
            raise RedisConnectionError("internal Redis address and credentials")
        return len(self.calls), 42


@pytest.fixture
def context(monkeypatch):
    users = {1: User(id=1, role="admin"), 2: User(id=2, role="user")}
    provider, redis = FakeProvider(), FakeRedis()
    monkeypatch.setitem(
        app.dependency_overrides, get_db,
        lambda: SimpleNamespace(get=lambda model, user_id: users.get(user_id)),
    )
    monkeypatch.setitem(
        app.dependency_overrides, admin.get_simulation_worker_provider, lambda: provider
    )
    monkeypatch.setattr(admin, "get_redis", lambda: redis)
    monkeypatch.setattr(admin, "get_settings", lambda: SimpleNamespace(rate_limit_per_minute=1))
    with TestClient(app) as client:
        yield client, users, provider, redis


@pytest.mark.parametrize("kind, status, code", [
    ("missing", 401, "TOKEN_MISSING"),
    ("invalid", 401, "TOKEN_INVALID"),
    ("expired", 401, "TOKEN_EXPIRED"),
    ("user", 403, "FORBIDDEN"),
    ("demoted", 403, "FORBIDDEN"),
    ("deleted", 401, "TOKEN_INVALID"),
])
def test_authorization_prevents_dispatch(context, kind, status, code):
    client, users, provider, redis = context
    headers = _token()
    if kind == "missing":
        headers = {}
    elif kind == "invalid":
        headers["Authorization"] += "broken"
    elif kind == "expired":
        headers = _token(now=datetime.now(timezone.utc) - timedelta(days=1))
    elif kind == "user":
        headers = _token(2, "user")
    elif kind == "demoted":
        users[1].role = "user"
    elif kind == "deleted":
        del users[1]
    response = client.post(URL, json=BODY, headers=headers)
    assert response.status_code == status
    assert response.json()["error"]["code"] == code
    if status == 401:
        assert response.headers["WWW-Authenticate"] == "Bearer"
    assert provider.calls == redis.calls == []


@pytest.mark.parametrize("url, change", [
    (URL.replace("busier", "invalid"), {}),
    (URL, {"scenario": "invalid"}),
    (URL, {"scenario": "normal"}),
    (URL, {"fixture": "invalid"}),
    (URL, {"admin_password": "private"}),
    (URL, {"database_url": "private"}),
    (URL, {"redis_url": "private"}),
    (URL, {"jwt_secret": "private"}),
])
def test_request_validation_prevents_dispatch(context, url, change):
    client, _, provider, redis = context
    response = client.post(url, json={**BODY, **change}, headers=_token())
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "VALIDATION_ERROR"
    assert "private" not in response.text
    assert provider.calls == redis.calls == []


def test_admin_success_and_rate_limit(context):
    client, _, provider, redis = context
    # The role is read from the database, even when the token claims a user role.
    response = client.post(URL, json=BODY, headers=_token(role="user"))
    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "completed"
    assert (body["before"]["current_score"], body["before"]["ratio"], body["before"]["category"]) == (
        10, 0.5, "QUIETER"
    )
    assert (body["after"]["current_score"], body["after"]["ratio"], body["after"]["category"]) == (
        30, 1.5, "BUSIER"
    )
    assert body["active_participant_count"] == len(body["accepted_events"]) == 20
    assert body["suppressed_events"][0]["status"] == "SUPPRESSED_COOLDOWN"
    assert body["suppressed_events"][0]["points"] == 0
    assert "event_id" not in body["accepted_events"][0]
    [call] = provider.calls
    assert (str(call["run_id"]), call["scenario"], call["fixture"]) == (
        body["run_id"], "busier", Fixture.PDF
    )
    assert redis.calls[0][1:] == (1, "ratelimit:admin:scenarios:1", 60)
    limited = client.post(URL, json=BODY, headers=_token())
    assert limited.status_code == 429
    assert limited.headers["Retry-After"] == "42"
    assert limited.json()["error"]["code"] == "RATE_LIMITED"
    assert len(provider.calls) == 1


def test_no_provider_returns_unavailable(context, monkeypatch):
    client, _, provider, redis = context
    monkeypatch.delitem(app.dependency_overrides, admin.get_simulation_worker_provider)
    response = client.post(URL, json=BODY, headers=_token())
    assert response.status_code == 503
    assert response.json()["error"]["code"] == "SIMULATION_WORKER_UNAVAILABLE"
    assert provider.calls == redis.calls == []


def test_redis_failure_stops_dispatch(context):
    client, _, provider, redis = context
    redis.failure = True
    response = client.post(URL, json=BODY, headers=_token())
    assert response.status_code == 503
    assert response.json()["error"]["code"] == "RATE_LIMIT_UNAVAILABLE"
    assert "credentials" not in response.text
    assert provider.calls == []


@pytest.mark.parametrize("failure, code", [
    (IsolationError("private"), "SIMULATION_ISOLATION_FAILED"),
    (SimulationFailed("private", 2, 1, "private"), "SIMULATION_FAILED"),
    (RuntimeError("private"), "SIMULATION_FAILED"),
])
def test_worker_failure_uses_safe_error_envelope(context, failure, code):
    client, _, provider, _ = context
    provider.failure = failure
    response = client.post(URL, json=BODY, headers=_token())
    assert response.status_code == 503
    assert response.json()["error"]["code"] == code
    assert set(response.json()) == {"error"}
    assert "private" not in response.text
    if isinstance(failure, SimulationFailed):
        assert "Attempts: 2. Confirmed outcomes: 1." in response.json()["error"]["message"]


def test_openapi_contains_models_and_bearer_security(context):
    client, _, _, _ = context
    schema = client.get("/openapi.json").json()
    route = schema["paths"]["/api/v1/admin/scenarios/{name}/run"]["post"]
    assert route["requestBody"]["content"]["application/json"]["schema"]["$ref"].endswith(
        "/AdminSimulationRequest"
    )
    assert route["responses"]["200"]["content"]["application/json"]["schema"]["$ref"].endswith(
        "/AdminSimulationResponse"
    )
    assert route["responses"]["422"]["content"]["application/json"]["schema"]["$ref"].endswith(
        "/ErrorResponse"
    )
    assert {"HTTPBearer": []} in route["security"]
