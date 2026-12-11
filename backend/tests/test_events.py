"""Integration tests for POST /events (#7) against the seeded PostgreSQL and a running Redis.

Requires: docker compose up -d, alembic upgrade head, python -m app.db.seed
Covers the state transition table of API_Contract.md v0.4 section 4.3, validation errors,
503 when Redis is down, the 60/min rate limit and concurrent requests (AC3).
"""

from concurrent.futures import ThreadPoolExecutor
from datetime import datetime

import pytest
from fastapi.testclient import TestClient
from redis import Redis
from redis.exceptions import RedisError
from sqlalchemy import delete, event, func, select

from app.core.config import get_settings
from app.core.rate_limit import rate_limit_key
from app.core.redis_client import get_redis
from app.core.security import create_access_token
from app.db.session import SessionLocal, get_db
from app.main import app
from app.models.event import InteractionEvent
from app.models.transit import BusStop

USER_ID = 1  # seeded demo user
LINE_ID = 1  # 19K
COOLDOWN_KEY = f"cooldown:{USER_ID}:LINE:{LINE_ID}"
AUTH = {"Authorization": f"Bearer {create_access_token(USER_ID, 'user')}"}

client = TestClient(app)

# Ids of the events inserted by the current test (the app runs in this process through
# TestClient). Assertions count and cleanup deletes only these rows, so events written by
# anything else meanwhile (manual testing in /docs, the mobile app, a simulation) are neither
# counted nor deleted.
_created_event_ids: list[int] = []


def _record_insert(_mapper, _connection, target: InteractionEvent) -> None:
    _created_event_ids.append(target.id)


def _redis() -> Redis:
    return Redis.from_url(get_settings().redis_url, decode_responses=True)


@pytest.fixture(autouse=True)
def clean_state():
    """Fresh Redis keys for the demo user and remove events created by each test."""
    redis = _redis()
    try:
        redis.ping()
    except RedisError:
        pytest.skip("Redis is required (docker compose up -d)")

    def reset_redis():
        redis.delete(COOLDOWN_KEY, f"cooldown:{USER_ID}:LINE:999", rate_limit_key(USER_ID))

    reset_redis()
    _created_event_ids.clear()
    event.listen(InteractionEvent, "after_insert", _record_insert)
    try:
        yield redis
    finally:
        event.remove(InteractionEvent, "after_insert", _record_insert)
        reset_redis()
        if _created_event_ids:
            with SessionLocal() as db:
                db.execute(delete(InteractionEvent).where(InteractionEvent.id.in_(_created_event_ids)))
                db.commit()
        _created_event_ids.clear()


def post_event(body: dict, headers: dict = AUTH):
    return client.post("/api/v1/events", json=body, headers=headers)


def stop_view(stop_id: int = 101, dwell: float = 4.2) -> dict:
    return {"event_type": "STOP_VIEW", "line_id": LINE_ID, "stop_id": stop_id, "dwell_seconds": dwell}


LINE_TRACKING = {"event_type": "LINE_TRACKING", "line_id": LINE_ID}


def stored(event_id: int) -> InteractionEvent:
    with SessionLocal() as db:
        return db.get(InteractionEvent, event_id)


def total_points() -> int:
    """ACCEPTED points of the demo user on 19K created by the current test only."""
    with SessionLocal() as db:
        return db.scalar(
            select(func.coalesce(func.sum(InteractionEvent.points), 0)).where(
                InteractionEvent.id.in_(_created_event_ids),
                InteractionEvent.user_id == USER_ID,
                InteractionEvent.line_id == LINE_ID,
                InteractionEvent.status == "ACCEPTED",
            )
        )


# --- state transition table (contract 4.3) ---------------------------------

def test_first_stop_view_is_accepted_with_one_point(clean_state):
    response = post_event(stop_view(dwell=4.2))

    assert response.status_code == 200
    body = response.json()
    assert body["status"] == "ACCEPTED"
    assert body["points"] == 1
    assert body["event_id"] > 0
    assert body["retry_after_seconds"] is None
    issued = datetime.fromisoformat(body["server_timestamp"])
    until = datetime.fromisoformat(body["cooldown_until"])
    assert (until - issued).total_seconds() == 900

    row = stored(body["event_id"])
    assert (row.user_id, row.line_id, row.stop_id) == (USER_ID, LINE_ID, 101)
    assert (row.event_type, row.status, row.points, row.dwell_seconds) == ("STOP_VIEW", "ACCEPTED", 1, 4.2)
    assert clean_state.get(COOLDOWN_KEY) == "1"
    assert 890 < clean_state.ttl(COOLDOWN_KEY) <= 900


def test_stop_view_under_three_seconds_is_not_eligible_and_saved_with_zero(clean_state):
    body = post_event(stop_view(dwell=2.9)).json()

    assert body["status"] == "NOT_ELIGIBLE"
    assert body["points"] == 0
    assert body["event_id"] > 0
    assert body["cooldown_until"] is None and body["retry_after_seconds"] is None
    assert stored(body["event_id"]).status == "NOT_ELIGIBLE"
    assert clean_state.get(COOLDOWN_KEY) is None  # does not start a window


def test_stop_view_of_exactly_three_seconds_counts():
    assert post_event(stop_view(dwell=3.0)).json()["points"] == 1


def test_second_stop_view_on_same_line_is_suppressed_and_not_saved():
    first = post_event(stop_view(stop_id=101)).json()
    second = post_event(stop_view(stop_id=102)).json()  # different stop, same line

    assert first["status"] == "ACCEPTED"
    assert second["status"] == "SUPPRESSED_COOLDOWN"
    assert second["event_id"] is None
    assert second["points"] == 0
    assert second["cooldown_until"] is None
    assert 0 < second["retry_after_seconds"] <= 900
    assert total_points() == 1


def test_line_tracking_after_stop_view_awards_two_and_refreshes_window(clean_state):
    post_event(stop_view())
    clean_state.expire(COOLDOWN_KEY, 100)  # pretend most of the window has passed

    body = post_event(LINE_TRACKING).json()

    assert body["status"] == "ACCEPTED"
    assert body["points"] == 2
    assert clean_state.get(COOLDOWN_KEY) == "3"
    assert clean_state.ttl(COOLDOWN_KEY) > 800  # refreshed to 900
    assert total_points() == 3


def test_direct_line_tracking_awards_three():
    body = post_event(LINE_TRACKING).json()
    assert (body["status"], body["points"]) == ("ACCEPTED", 3)


def test_everything_after_cap_is_suppressed():
    post_event(LINE_TRACKING)

    assert post_event(stop_view()).json()["status"] == "SUPPRESSED_COOLDOWN"
    assert post_event(LINE_TRACKING).json()["status"] == "SUPPRESSED_COOLDOWN"
    assert total_points() == 3


def test_short_view_during_cooldown_is_still_not_eligible_and_keeps_ttl(clean_state):
    post_event(stop_view())
    clean_state.expire(COOLDOWN_KEY, 100)

    body = post_event(stop_view(dwell=1.0)).json()

    assert body["status"] == "NOT_ELIGIBLE"
    assert clean_state.ttl(COOLDOWN_KEY) <= 100  # 0-point events don't extend the window


def test_user_id_in_body_is_ignored_and_taken_from_token():
    body = post_event({**stop_view(), "user_id": 2}).json()
    assert stored(body["event_id"]).user_id == USER_ID


# --- validation ----------------------------------------------------------------

@pytest.mark.parametrize(
    ("payload", "message_part"),
    [
        ({"event_type": "STOP_VIEW", "line_id": 1, "dwell_seconds": 4.0}, "stop_id is required"),
        ({"event_type": "STOP_VIEW", "line_id": 1, "stop_id": 101}, "dwell_seconds is required"),
        ({**LINE_TRACKING, "stop_id": 101}, "must not include"),
        ({**LINE_TRACKING, "dwell_seconds": 5.0}, "must not include"),
    ],
)
def test_business_rule_violations_return_400_invalid_event(payload, message_part):
    response = post_event(payload)
    assert response.status_code == 400
    assert response.json()["error"]["code"] == "INVALID_EVENT"
    assert message_part in response.json()["error"]["message"]


def test_stop_not_on_line_returns_400():
    with SessionLocal() as db:
        stop = BusStop(name="Temporary stop not on 19K")
        db.add(stop)
        db.commit()
        stop_id = stop.id
    try:
        response = post_event(stop_view(stop_id=stop_id))
        assert response.status_code == 400
        assert "does not belong to line" in response.json()["error"]["message"]
    finally:
        with SessionLocal() as db:
            db.execute(delete(BusStop).where(BusStop.id == stop_id))
            db.commit()


@pytest.mark.parametrize(
    "payload",
    [
        {**LINE_TRACKING, "line_id": 999},
        stop_view(stop_id=99999),
    ],
)
def test_unknown_line_or_stop_returns_404(payload):
    response = post_event(payload)
    assert response.status_code == 404
    assert response.json()["error"]["code"] == "NOT_FOUND"


@pytest.mark.parametrize(
    "payload",
    [
        stop_view(dwell=-1),
        {"event_type": "CLICK", "line_id": 1},
        {"event_type": "LINE_TRACKING"},
        {"event_type": "LINE_TRACKING", "line_id": "abc"},
    ],
)
def test_wrong_types_return_422(payload):
    response = post_event(payload)
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "VALIDATION_ERROR"


def test_missing_token_returns_401():
    response = client.post("/api/v1/events", json=LINE_TRACKING)
    assert response.status_code == 401
    assert response.json()["error"]["code"] == "TOKEN_MISSING"


# --- Redis down (NFR-05) ----------------------------------------------------

def test_redis_down_returns_503_and_saves_nothing():
    app.dependency_overrides[get_redis] = lambda: Redis(
        host="127.0.0.1", port=1, socket_connect_timeout=0.2, socket_timeout=0.2
    )
    try:
        response = post_event(LINE_TRACKING)
    finally:
        app.dependency_overrides.clear()

    assert response.status_code == 503
    assert response.json()["error"]["code"] == "COOLDOWN_UNAVAILABLE"
    assert total_points() == 0


# --- database failure after the cooldown was set (review on #40) -------------

def _db_with_failing_commit():
    """Session whose commit() always fails, like a dropped DB connection."""
    from sqlalchemy.exc import OperationalError

    db = SessionLocal()

    def failing_commit():
        raise OperationalError("COMMIT", {}, Exception("database connection lost"))

    db.commit = failing_commit
    try:
        yield db
    finally:
        db.close()


def _post_with_failing_commit(body: dict):
    app.dependency_overrides[get_db] = _db_with_failing_commit
    try:
        return post_event(body)
    finally:
        app.dependency_overrides.clear()


@pytest.mark.parametrize(("body", "points"), [(stop_view(), 1), (LINE_TRACKING, 3)])
def test_failed_save_releases_cooldown_and_retry_is_scored(clean_state, body, points):
    failed = _post_with_failing_commit(body)

    assert failed.status_code == 503
    assert failed.json()["error"]["code"] == "EVENT_NOT_SAVED"
    assert clean_state.get(COOLDOWN_KEY) is None  # cooldown released
    assert total_points() == 0

    retry = post_event(body).json()
    assert (retry["status"], retry["points"]) == ("ACCEPTED", points)
    assert total_points() == points


def test_failed_upgrade_restores_previous_point_and_retry_gets_plus_two(clean_state):
    assert post_event(stop_view()).json()["points"] == 1

    failed = _post_with_failing_commit(LINE_TRACKING)

    assert failed.status_code == 503
    assert clean_state.get(COOLDOWN_KEY) == "1"  # back to the stored stop view
    assert clean_state.ttl(COOLDOWN_KEY) > 0
    retry = post_event(LINE_TRACKING).json()
    assert (retry["status"], retry["points"]) == ("ACCEPTED", 2)
    assert total_points() == 3


def test_failed_not_eligible_save_returns_503_without_touching_redis(clean_state):
    failed = _post_with_failing_commit(stop_view(dwell=1.0))

    assert failed.status_code == 503
    assert failed.json()["error"]["code"] == "EVENT_NOT_SAVED"
    assert clean_state.get(COOLDOWN_KEY) is None


def _db_with_failing_refresh():
    """Session where refresh() fails; commit() works. Must not lead to a released cooldown."""
    from sqlalchemy.exc import OperationalError

    db = SessionLocal()

    def failing_refresh(*_args, **_kwargs):
        raise OperationalError("SELECT", {}, Exception("connection lost after commit"))

    db.refresh = failing_refresh
    try:
        yield db
    finally:
        db.close()


def test_failure_after_commit_cannot_release_a_stored_event(clean_state):
    """Review on #40: commit OK + refresh error used to release the cooldown of a saved row."""
    app.dependency_overrides[get_db] = _db_with_failing_refresh
    try:
        body = post_event(stop_view()).json()
    finally:
        app.dependency_overrides.clear()

    assert (body["status"], body["points"]) == ("ACCEPTED", 1)
    assert stored(body["event_id"]).points == 1
    assert clean_state.get(COOLDOWN_KEY) == "1"  # cooldown kept, matches the stored row
    assert post_event(stop_view(stop_id=102)).json()["status"] == "SUPPRESSED_COOLDOWN"
    assert total_points() == 1


def test_failed_plus_one_after_concurrent_plus_two_never_exceeds_cap(clean_state):
    """Review on #40: +1 awarded in Redis, a concurrent +2 is saved, then the +1 save fails.

    The release must not lower the key under the +2 that is already stored, otherwise a
    later event could push the user above 3 points. Result: Redis 3, DB 2, cap respected.
    """
    from app.services.cooldown import CooldownManager
    from app.services.event import EventService

    cooldown = CooldownManager(clean_state)
    in_flight = cooldown.setCooldown(user_id=USER_ID, line_id=LINE_ID, eligible_points=1)
    assert in_flight.points == 1  # request A: +1 in Redis, not saved yet

    concurrent = post_event(LINE_TRACKING).json()  # request B: upgrades 1 -> 3 and is saved
    assert (concurrent["status"], concurrent["points"]) == ("ACCEPTED", 2)

    EventService._release(cooldown, USER_ID, LINE_ID, in_flight.points)  # A's save failed

    assert clean_state.get(COOLDOWN_KEY) == "3"
    assert total_points() == 2
    for body in (stop_view(), LINE_TRACKING):
        assert post_event(body).json()["status"] == "SUPPRESSED_COOLDOWN"
    assert total_points() == 2  # never above the 3-point cap, nothing counted twice


def test_release_does_not_overwrite_a_newer_value(clean_state):
    from app.services.cooldown import CooldownManager

    clean_state.set(COOLDOWN_KEY, 3, ex=900)  # e.g. another request already upgraded
    released = CooldownManager(clean_state).releaseCooldown(
        user_id=USER_ID, line_id=LINE_ID, awarded_points=1
    )

    assert released is False
    assert clean_state.get(COOLDOWN_KEY) == "3"


# --- rate limit (NFR-02) ----------------------------------------------------

def test_rate_limit_returns_429_with_retry_after(monkeypatch):
    monkeypatch.setattr(get_settings(), "rate_limit_per_minute", 3)

    statuses = [post_event(stop_view(dwell=1.0)).status_code for _ in range(4)]

    assert statuses == [200, 200, 200, 429]
    blocked = post_event(stop_view(dwell=1.0))
    assert blocked.json()["error"]["code"] == "RATE_LIMITED"
    assert 1 <= int(blocked.headers["Retry-After"]) <= 60


def test_rate_limit_is_per_user(monkeypatch):
    monkeypatch.setattr(get_settings(), "rate_limit_per_minute", 1)
    other_user = {"Authorization": f"Bearer {create_access_token(2, 'admin')}"}
    redis = _redis()
    redis.delete(rate_limit_key(2), "cooldown:2:LINE:1")
    try:
        assert post_event(stop_view(dwell=1.0)).status_code == 200
        assert post_event(stop_view(dwell=1.0)).status_code == 429
        assert post_event(stop_view(dwell=1.0), headers=other_user).status_code == 200
    finally:
        redis.delete(rate_limit_key(2), "cooldown:2:LINE:1")


# --- concurrency (AC3) ------------------------------------------------------

def test_concurrent_requests_never_exceed_three_points_per_line():
    payloads = [stop_view(stop_id=100 + i % 5) for i in range(20)] + [LINE_TRACKING] * 20

    with ThreadPoolExecutor(max_workers=16) as pool:
        responses = list(pool.map(post_event, payloads))

    assert all(r.status_code == 200 for r in responses)
    assert sum(r.json()["points"] for r in responses) == 3
    assert total_points() == 3
