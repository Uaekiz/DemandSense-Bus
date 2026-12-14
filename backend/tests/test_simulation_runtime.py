"""Runtime checks requiring separately provisioned, disposable loopback fixtures."""

import json
import os
import socket
import subprocess
import time
from dataclasses import replace
from datetime import datetime, timedelta, timezone

import jwt
import pytest
from fastapi.security import HTTPAuthorizationCredentials
from redis import Redis
from redis.exceptions import RedisError
from sqlalchemy import create_engine, func, select
from sqlalchemy.orm import Session

from app.core import security
from app.core.errors import ApiError
from app.models.event import InteractionEvent
from app.models.user import User
from app.simulation import runner
from app.simulation.isolation import IsolationError, SimulationTarget, claim_fixture, open_fixture
from app.simulation.runner import Fixture, SimulationFailed, _WorkerTokens, run_simulation


@pytest.fixture
def targets():
    raw = os.environ.get("SIMULATION_TEST_TARGETS")
    if not raw:
        pytest.skip("SIMULATION_TEST_TARGETS is not set (isolated simulation runtime required).")
    return {
        name: SimulationTarget(**target)
        for name, target in json.loads(raw).items()
    }


@pytest.fixture
def password():
    value = os.environ.get("SIMULATION_TEST_ADMIN_PASSWORD")
    if not value:
        pytest.skip("SIMULATION_TEST_ADMIN_PASSWORD is not set (isolated simulation runtime required).")
    return value


def _bearer(token):
    return HTTPAuthorizationCredentials(scheme="Bearer", credentials=token)


def _assert_token_error(authority, token, code="TOKEN_INVALID"):
    with pytest.raises(ApiError) as exc:
        authority.authenticate(None, _bearer(token))
    assert exc.value.code == code


def test_worker_token_boundaries(monkeypatch):
    from secrets import token_hex
    from types import SimpleNamespace

    settings = SimpleNamespace(
        jwt_secret=token_hex(32), jwt_algorithm="HS256", jwt_expire_minutes=60
    )
    monkeypatch.setattr(security, "get_settings", lambda: settings)
    authority = _WorkerTokens()
    user = User(id=7, role="user")
    worker_token = authority.issue(user)
    _assert_token_error(authority, security.create_access_token(user.id, user.role))
    _assert_token_error(_WorkerTokens(), worker_token)
    with pytest.raises(ApiError) as exc:
        security.decode_access_token(worker_token)
    assert exc.value.code == "TOKEN_INVALID"
    settings.jwt_secret = token_hex(32)
    assert authority.authenticate(SimpleNamespace(get=lambda *_: user), _bearer(worker_token)) is user
    _assert_token_error(authority, security.create_access_token(user.id, user.role))


@pytest.mark.parametrize("defect", ["issuer", "expired", "missing_iat", "future_iat", "signature"])
def test_worker_checks_claims(defect):
    authority = _WorkerTokens()
    now = datetime.now(timezone.utc)
    claims = {"sub": "7", "iss": runner._JWT_ISSUER, "iat": now, "exp": now + timedelta(minutes=1)}
    key = authority._key
    if defect == "issuer":
        claims["iss"] = "another-issuer"
    elif defect == "expired":
        claims["iat"] = now - timedelta(minutes=2)
        claims["exp"] = now - timedelta(minutes=1)
    elif defect == "missing_iat":
        del claims["iat"]
    elif defect == "future_iat":
        claims["iat"] = now + timedelta(seconds=30)
    else:
        key = bytes(value ^ 1 for value in key)
    token = jwt.encode(claims, key, algorithm="HS256")
    _assert_token_error(authority, token, "TOKEN_EXPIRED" if defect == "expired" else "TOKEN_INVALID")


def test_non_loopback_rejected(targets, monkeypatch):
    from pathlib import Path

    monkeypatch.setattr(Path, "iterdir", lambda _: iter((Path("lo"), Path("eth0"))))
    with pytest.raises(IsolationError, match="loopback-only"), open_fixture(targets["markdown"]):
        pytest.fail("An externally routed worker reached a fixture")


def _count(target):
    engine = create_engine(target.database_url)
    try:
        with Session(engine) as db:
            return db.scalar(select(func.count(InteractionEvent.id)))
    finally:
        engine.dispose()


def test_wrong_service_identity_and_concurrent_lock(targets):
    target = targets["markdown"]
    with pytest.raises(IsolationError, match="PostgreSQL identity"):
        with open_fixture(replace(target, postgres_system_id="0")):
            pytest.fail("Wrong PostgreSQL identity was accepted")
    with pytest.raises(RedisError, match="Redis fixture identity mismatch"):
        with open_fixture(replace(target, redis_run_id="0")) as (_, redis):
            claim_fixture(redis)
    with Redis.from_url(target.redis_url) as observer:
        assert observer.dbsize() == 0
    assert _count(target) == 0
    with open_fixture(target):
        with pytest.raises(IsolationError, match="already in use"), open_fixture(target):
            pytest.fail("Two independent database sessions acquired the lock")


def test_invalid_admin_cannot_submit(targets, password, monkeypatch):
    target = targets["markdown"]
    with pytest.raises(SimulationFailed, match="INVALID_CREDENTIALS"):
        run_simulation(target, password + "x", fixture=Fixture.MARKDOWN)
    from app.simulation.generator import generate_users

    monkeypatch.setattr(runner, "FIXTURE_ADMIN", generate_users()[0]["email"])
    with pytest.raises(SimulationFailed, match="FORBIDDEN"):
        run_simulation(target, password, fixture=Fixture.MARKDOWN)
    assert _count(target) == 0
    with Redis.from_url(target.redis_url) as observer:
        assert observer.dbsize() == 0


@pytest.mark.parametrize(
    "name, fixture, scenario, before, after, baseline, ratio, category",
    [
        ("markdown", Fixture.MARKDOWN, "busier", 0, 20, 10, 2.0, "BUSIER"),
        ("pdf", Fixture.PDF, "busier", 10, 30, 20, 1.5, "BUSIER"),
        ("quieter", Fixture.MARKDOWN, "quieter", 0, 7, 10, 0.7, "QUIETER"),
        ("normal", Fixture.MARKDOWN, "normal", 0, 10, 10, 1.0, "NORMAL"),
    ],
)
def test_real_scenarios(targets, password, name, fixture, scenario, before, after,
                        baseline, ratio, category):
    target = targets[name]
    result = run_simulation(target, password, fixture=fixture, scenario=scenario)
    assert (result.before.current_score, result.before.baseline_score, result.before.ratio,
            result.before.category) == (before, baseline, before / baseline, "QUIETER")
    assert (result.after.current_score, result.after.baseline_score, result.after.ratio,
            result.after.category) == (after, baseline, ratio, category)
    assert len(result.events) == after - before
    assert all(item.status == "ACCEPTED" and item.points == 1 for item in result.events)
    assert (result.duplicate.status, result.duplicate.points) == ("SUPPRESSED_COOLDOWN", 0)
    engine = create_engine(target.database_url)
    try:
        with Session(engine) as db:
            participants = db.execute(select(
                InteractionEvent.id, User.email
            ).join(User, InteractionEvent.user_id == User.id)).all()
        from app.simulation.generator import generate_users

        assert len(participants) == after
        assert len({email for _, email in participants}) == after
        event_ids = {item.event_id for item in result.events}
        assert {email for event_id, email in participants if event_id in event_ids} <= {
            user["email"] for user in generate_users()
        }
    finally:
        engine.dispose()
    with pytest.raises(SimulationFailed, match="fresh simulation fixture"):
        run_simulation(target, password, fixture=fixture, scenario=scenario)


def test_rate_limit_is_enforced(targets, password, monkeypatch):
    from types import SimpleNamespace
    from app.core import rate_limit

    target = targets["rate"]
    monkeypatch.setattr(rate_limit, "get_settings", lambda: SimpleNamespace(rate_limit_per_minute=1))
    with pytest.raises(SimulationFailed, match="HTTP 429") as exc:
        run_simulation(target, password, fixture=Fixture.MARKDOWN, scenario="quieter")
    assert exc.value.phase == "cooldown demonstration"
    assert exc.value.confirmed_events == _count(target) == 7
    assert exc.value.partial_result_possible


def test_redis_connection_loss_during_rate_limit(targets, password, monkeypatch):
    target = targets["partial"]
    original_submit = runner._submit
    requests = 0

    def interrupt(client, token, event):
        nonlocal requests
        requests += 1
        if requests == 2:
            with Redis.from_url(target.redis_url) as observer:
                assert observer.client_kill_filter(_type="normal", skipme=True) >= 1
        return original_submit(client, token, event)

    monkeypatch.setattr(runner, "_submit", interrupt)
    with pytest.raises(SimulationFailed, match="verified Redis fixture connection") as exc:
        run_simulation(target, password, fixture=Fixture.MARKDOWN)
    assert (exc.value.attempted_events, exc.value.confirmed_events) == (2, 1)
    assert exc.value.partial_result_possible
    assert _count(target) == 1
    with Redis.from_url(target.redis_url) as observer:
        assert len(list(observer.scan_iter("ratelimit:events:*"))) == 1


def test_slot_crossing_aborts_after_commit(targets, password, monkeypatch):
    target = targets["slot"]
    original_submit = runner._submit
    original_slot = runner.BaselineEvaluator.slot_index

    def cross_slot(client, token, event):
        result = original_submit(client, token, event)
        monkeypatch.setattr(runner.BaselineEvaluator, "slot_index",
                            staticmethod(lambda instant: (original_slot(instant) + 1) % 96))
        return result

    monkeypatch.setattr(runner, "_submit", cross_slot)
    with pytest.raises(SimulationFailed, match="baseline slot was crossed") as exc:
        run_simulation(target, password, fixture=Fixture.MARKDOWN)
    assert exc.value.partial_result_possible
    assert exc.value.confirmed_events == _count(target) == 1


def test_restarted_redis_rejects_commands_on_old_fixture(targets):
    with socket.socket() as reservation:
        reservation.bind(("127.0.0.1", 0))
        port = reservation.getsockname()[1]
    url = f"redis://127.0.0.1:{port}/0"

    def start():
        process = subprocess.Popen(
            ["redis-server", "--bind", "127.0.0.1", "--port", str(port),
             "--save", "", "--appendonly", "no"],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        try:
            with Redis.from_url(url, socket_connect_timeout=1) as client:
                for _ in range(50):
                    try:
                        return process, client.info("server")["run_id"]
                    except RedisError:
                        if process.poll() is not None:
                            raise
                        time.sleep(0.02)
            pytest.fail("Temporary Redis did not start")
        except BaseException:
            process.terminate()
            process.wait(timeout=5)
            raise

    original, identity = start()
    replacement = None
    try:
        # The lock is held against an unused fixture and no event is submitted.
        target = replace(targets["restart"], redis_url=url, redis_run_id=identity)
        with open_fixture(target) as (_, verified):
            original.terminate()
            original.wait(timeout=5)
            replacement, replacement_id = start()
            assert replacement_id != identity
            with pytest.raises(IsolationError):
                verified.set("unexpected", "1")
            with pytest.raises(IsolationError):
                verified.eval("return redis.call('SET', KEYS[1], '1')", 1, "unexpected")
            with Redis.from_url(url) as observer:
                assert observer.dbsize() == 0
    finally:
        for process in (original, replacement):
            if process is not None and process.poll() is None:
                process.terminate()
                process.wait(timeout=5)
