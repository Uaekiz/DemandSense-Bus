"""Run a single scenario through the regular event router in a disposable worker."""

from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from enum import Enum
from secrets import token_bytes

import jwt
from fastapi import Depends, FastAPI
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.api.deps import get_current_user, require_admin
from app.api.v1.endpoints.events import router as events_router
from app.core.errors import ApiError, register_error_handlers
from app.core.redis_client import get_redis
from app.core.security import verify_password_or_dummy
from app.db.session import get_db
from app.models.transit import BusLine, LineStop
from app.models.user import User
from app.schemas.demand import DemandResponse
from app.schemas.event import EventResponse
from app.services.baseline import BaselineEvaluator
from app.services.demand import WINDOW_SECONDS, DemandService
from app.simulation.generator import LINE_ID, SCENARIOS, STOP_ID, generate_scenario, generate_users
from app.simulation.isolation import (
    IsolationError,
    SimulationTarget,
    claim_fixture,
    open_fixture,
)

FIXTURE_ADMIN = "admin@simulation.invalid"
_WARMUP_USERS = tuple(f"warmup{i:02d}@simulation.invalid" for i in range(1, 11))
_JWT_ISSUER = "demandsense-isolated-simulation"
_BEARER = HTTPBearer(auto_error=False)


class _WorkerTokens:
    """In-memory signing authority for one run, independent of application settings."""

    def __init__(self):
        self._key = token_bytes(32)

    def issue(self, user: User) -> str:
        now = datetime.now(timezone.utc)
        return jwt.encode(
            {"sub": str(user.id), "iss": _JWT_ISSUER, "iat": now,
             "exp": now + timedelta(minutes=15)},
            self._key,
            algorithm="HS256",
        )

    def authenticate(self, db: Session, credentials: HTTPAuthorizationCredentials | None) -> User:
        headers = {"WWW-Authenticate": "Bearer"}
        if credentials is None or not credentials.credentials:
            raise ApiError(401, "TOKEN_MISSING", "Bearer token is required.", headers)
        try:
            claims = jwt.decode(
                credentials.credentials,
                self._key,
                algorithms=["HS256"],
                issuer=_JWT_ISSUER,
                options={"require": ["sub", "iss", "iat", "exp"]},
            )
            user_id = int(claims["sub"])
        except jwt.ExpiredSignatureError:
            raise ApiError(401, "TOKEN_EXPIRED", "Access token has expired.", headers) from None
        except (jwt.InvalidTokenError, TypeError, ValueError):
            raise ApiError(401, "TOKEN_INVALID", "Access token is invalid.", headers) from None
        user = db.get(User, user_id)
        if user is None:
            raise ApiError(401, "TOKEN_INVALID", "Access token is invalid.", headers)
        return user


class Fixture(Enum):
    MARKDOWN = (10, 0)
    PDF = (20, 10)


class SimulationFailed(RuntimeError):
    def __init__(self, phase: str, attempted_events: int, confirmed_events: int, reason: str):
        super().__init__(f"Simulation failed in {phase}. {reason}")
        self.phase = phase
        self.attempted_events = attempted_events
        self.confirmed_events = confirmed_events
        self.partial_result_possible = attempted_events > 0


@dataclass(frozen=True)
class SimulationResult:
    before: DemandResponse
    after: DemandResponse
    events: tuple[EventResponse, ...]
    duplicate: EventResponse


def _submit(client: TestClient, token: str, event: dict) -> EventResponse:
    response = client.post(
        "/events",
        headers={"Authorization": f"Bearer {token}"},
        json={key: event[key] for key in ("event_type", "line_id", "stop_id", "dwell_seconds")},
    )
    if response.status_code != 200:
        raise IsolationError(f"Event pipeline returned HTTP {response.status_code}.")
    return EventResponse.model_validate(response.json())


def run_simulation(
    target: SimulationTarget,
    admin_password: str,
    *,
    fixture: Fixture,
    scenario: str = "busier",
) -> SimulationResult:
    """Use one pre-provisioned fixture with an empty event table and Redis DB.

    Provision the reserved admin, generator users, and PDF warm-up users with
    isolated credentials. Seed the pilot and set its baselines to the fixture value.
    Replace the disposable fixture before every retry or subsequent run.
    """
    if scenario not in SCENARIOS:
        raise ValueError("Unsupported simulation scenario.")
    baseline, initial_score = fixture.value
    reference = datetime.now(timezone.utc)
    slot = BaselineEvaluator.slot_index(reference)
    expected_emails = tuple(user["email"] for user in generate_users())
    warmup = _WARMUP_USERS if initial_score else ()
    planned = generate_scenario(scenario, reference_time=reference)["events"]
    phase = "preflight"
    attempted = confirmed = 0

    try:
        worker_tokens = _WorkerTokens()
        with open_fixture(target) as (sessions, redis):
            with sessions() as db:
                admin = db.scalar(select(User).where(User.email == FIXTURE_ADMIN))
                password_ok = verify_password_or_dummy(
                    admin_password, admin.password_hash if admin else None
                )
                if admin is None or not password_ok:
                    raise ApiError(401, "INVALID_CREDENTIALS", "Invalid fixture credentials.")
                require_admin(admin)
                users = {
                    user.email: user for user in db.scalars(
                        select(User).where(User.email.in_(expected_emails + warmup))
                    )
                }
                if len(users) != len(expected_emails) + len(warmup) or any(
                    user.role != "user" for user in users.values()
                ):
                    raise IsolationError("The synthetic user fixture is incomplete.")
                line = db.get(BusLine, LINE_ID)
                if line is None or line.code != "19K" or db.get(LineStop, (LINE_ID, STOP_ID)) is None:
                    raise IsolationError("The pilot line and stop fixture are required.")
                evaluation = BaselineEvaluator.evaluateDemand(
                    db, line_id=LINE_ID, current_score=0, instant=reference
                )
                if evaluation.baseline_score != baseline:
                    raise IsolationError("The slot baseline does not match the selected fixture.")
                tokens = {email: worker_tokens.issue(user)
                          for email, user in users.items()}

            def fixture_db():
                with sessions() as db:
                    yield db

            def fixture_redis():
                return redis

            def fixture_user(
                credentials: HTTPAuthorizationCredentials | None = Depends(_BEARER),
                db: Session = Depends(get_db),
            ) -> User:
                return worker_tokens.authenticate(db, credentials)

            app = FastAPI()
            register_error_handlers(app)
            app.include_router(events_router)
            app.dependency_overrides.update({
                get_db: fixture_db,
                get_redis: fixture_redis,
                get_current_user: fixture_user,
            })
            demand = DemandService()

            def snapshot(expected_score: int) -> DemandResponse:
                with sessions() as db:
                    result = demand.getLineDemand(db, LINE_ID)
                if (
                    BaselineEvaluator.slot_index(result.calculated_at) != slot
                    or not 0 <= (result.calculated_at - reference).total_seconds() < WINDOW_SECONDS
                    or result.current_score != expected_score
                    or result.baseline_score != baseline
                ):
                    raise IsolationError("The fixture changed or the baseline slot was crossed.")
                return result

            def submit(client: TestClient, email: str, event: dict, *, duplicate=False):
                nonlocal attempted, confirmed
                if BaselineEvaluator.slot_index(datetime.now(timezone.utc)) != slot:
                    raise IsolationError("The baseline slot was crossed.")
                attempted += 1
                result = _submit(client, tokens[email], event)
                expected = ("SUPPRESSED_COOLDOWN", 0) if duplicate else ("ACCEPTED", 1)
                if (result.status, result.points) != expected:
                    raise IsolationError("The event pipeline returned an unexpected scoring result.")
                if (result.event_id is None) != duplicate:
                    raise IsolationError("The event pipeline returned an unexpected persistence result.")
                confirmed += 1
                return result

            snapshot(0)
            phase = "fixture claim"
            claim_fixture(redis)
            with TestClient(app) as client:
                phase = "warm-up"
                for email in warmup:
                    submit(client, email, planned[0])
                before = snapshot(initial_score)
                phase = "scenario"
                events = tuple(submit(client, event["user_email"], event) for event in planned)
                phase = "cooldown demonstration"
                duplicate = submit(client, planned[0]["user_email"], planned[0], duplicate=True)
                phase = "final verification"
                after = snapshot(initial_score + len(events))
                redis.ping()
            return SimulationResult(before, after, events, duplicate)
    except Exception as exc:
        # The original error may include connection information. EventService
        # commits independently, so a missing response can still mean a write.
        if isinstance(exc, IsolationError):
            reason = str(exc)
        elif isinstance(exc, ApiError):
            reason = exc.code
        else:
            reason = type(exc).__name__
        raise SimulationFailed(phase, attempted, confirmed, reason) from None
