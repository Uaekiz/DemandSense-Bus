"""Internal worker process. Only the trusted host manager supplies stdin."""

import json
import os
import secrets
import subprocess
import sys

from redis import Redis
from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session
from sqlalchemy.pool import NullPool

from app.core.security import hash_password
from app.db.models import BusLine, BusStop, HistoricalBaseline, LineStop, User
from app.db.seed import PILOT_LINES, PILOT_LINE_STOPS, PILOT_STOPS
from app.schemas.admin import AdminSimulationRequest
from app.services.admin import execute_on_worker
from app.simulation.evidence import phase_record
from app.simulation.generator import LINE_ID, generate_users
from app.simulation.isolation import IsolationError, SimulationTarget, _check_boundary
from app.simulation.provider import RESULT
from app.simulation.runner import FIXTURE_ADMIN, Fixture, SimulationFailed, _WARMUP_USERS


def _report(phase, code, stdout="", stderr=""):
    def _text(value):
        return value.decode("utf-8", "replace") if isinstance(value, bytes) else value or ""

    print(json.dumps(phase_record(phase, code, _text(stdout), _text(stderr))),
          file=sys.stderr, flush=True)


def _migrate(target: SimulationTarget) -> None:
    try:
        result = subprocess.run(
            [sys.executable, "-B", "-m", "alembic", "upgrade", "head"],
            env={**os.environ, "DATABASE_URL": target.database_url, "REDIS_URL": target.redis_url},
            capture_output=True, timeout=45, check=False,
        )
    except subprocess.TimeoutExpired as exc:
        _report("migration", None, exc.stdout, exc.stderr)
        raise
    except OSError:
        _report("migration", None)
        raise
    _report("migration", result.returncode, result.stdout, result.stderr)
    result.check_returncode()


def prepare(target: SimulationTarget, password: str, fixture: Fixture) -> None:
    _check_boundary(target)
    engine = create_engine(target.database_url, poolclass=NullPool, connect_args={"connect_timeout": 3})
    try:
        with engine.connect() as db, Redis.from_url(
            target.redis_url, decode_responses=True, socket_timeout=2, socket_connect_timeout=2
        ) as redis:
            identity = db.execute(text(
                "SELECT current_database(), system_identifier::text FROM pg_catalog.pg_control_system()"
            )).one()
            role = db.execute(text(
                "SELECT rolname, rolsuper OR rolcreatedb OR rolcreaterole OR rolreplication OR"
                " rolbypassrls FROM pg_catalog.pg_roles WHERE rolname = current_user"
            )).one()
            if (
                identity != ("demandsense_simulation", target.postgres_system_id)
                or role != ("fixture", False)
                or redis.info("server").get("run_id") != target.redis_run_id
                or redis.dbsize() != 0
                or db.scalar(text("SELECT to_regclass('public.alembic_version')")) is not None
            ):
                raise IsolationError("Unexpected fixture binding or state.")

        _migrate(target)
        _seed(engine, password, fixture)
    finally:
        engine.dispose()


def _seed(engine, password: str, fixture: Fixture) -> None:
    try:
        with Session(engine) as db, db.begin():
            db.add_all(BusLine(**row) for row in PILOT_LINES)
            db.add_all(BusStop(**row) for row in PILOT_STOPS)
            db.flush()
            db.add_all(LineStop(**row) for row in PILOT_LINE_STOPS)
            baseline, initial_score = fixture.value
            db.add_all(
                HistoricalBaseline(line_id=LINE_ID, slot_index=slot, baseline_score=baseline)
                for slot in range(96)
            )
            db.add(User(email=FIXTURE_ADMIN, display_name="Fixture admin", role="admin",
                        password_hash=hash_password(password)))
            # The runner signs short-lived tokens for participants; no known password is needed.
            participant_hash = hash_password(secrets.token_hex(24))
            db.add_all(User(**row, password_hash=participant_hash) for row in generate_users())
            if initial_score:
                db.add_all(
                    User(email=email, display_name="Fixture warm-up", role="user",
                         password_hash=participant_hash)
                    for email in _WARMUP_USERS
                )
    except Exception:
        _report("seed", 1)
        raise
    else:
        _report("seed", 0)


def main() -> None:
    action, = sys.argv[1:]
    if action not in ("prepare", "run"):
        raise SystemExit(2)
    try:
        values = json.loads(sys.stdin.buffer.read(8193))
        request = AdminSimulationRequest(scenario=values["scenario"], fixture=values["fixture"])
        fixture = Fixture[request.fixture.upper()]
        target = SimulationTarget(**values["target"])
        if action == "prepare":
            prepare(target, values["admin_password"], fixture)
            reply = {"state": "prepared"}
        else:
            result = execute_on_worker(
                target, values["admin_password"], scenario=request.scenario, fixture=fixture
            )
            reply = {"state": "completed", "result": RESULT.dump_python(result, mode="json")}
            _report("runner", 0)
    except SimulationFailed as exc:
        reply = {"state": "failed", "attempted_events": exc.attempted_events,
                 "confirmed_events": exc.confirmed_events}
        _report("runner", 1)
    except Exception:
        reply = {"state": "failed" if action == "prepare" else "unknown"}
        if action == "run":
            _report("runner", 1)
    print(json.dumps(reply, separators=(",", ":")))


if __name__ == "__main__":
    main()
