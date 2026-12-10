"""Integration tests for GET /lines/{line_id}/demand (#10) against the seeded PostgreSQL.

Requires: docker compose up -d, alembic upgrade head, python -m app.db.seed
The clock is fixed to NOW (a date with no other events), so only the rows a test inserts
are counted. Each test restores the baseline row it changed and deletes only the events it
created (tracked by id), so rows written by anything else during the test are never touched.
"""

from datetime import datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient
from redis import Redis
from redis.exceptions import RedisError
from sqlalchemy import delete, select

from app.core.config import get_settings
from app.core.rate_limit import rate_limit_key
from app.core.security import create_access_token
from app.db.session import SessionLocal
from app.main import app
from app.models.baseline import HistoricalBaseline
from app.models.event import InteractionEvent
from app.services import demand as demand_module
from app.services.baseline import BaselineEvaluator

LINE_ID = 1  # 19K
DEMO_USER = 1
ADMIN_USER = 2
AUTH = {"Authorization": f"Bearer {create_access_token(DEMO_USER, 'user')}"}

# 09:30 UTC = 12:30 Istanbul -> slot 50. Old enough that no real events exist around it.
NOW = datetime(2020, 1, 6, 9, 30, tzinfo=timezone.utc)
SLOT = BaselineEvaluator.slot_index(NOW)
URL = f"/api/v1/lines/{LINE_ID}/demand"
DISCLAIMER = "Estimated from in-app interest. Not a passenger count or vehicle occupancy."

client = TestClient(app)

# Ids of the events the current test created; the fixture deletes exactly these rows.
_created_event_ids: list[int] = []


@pytest.fixture(autouse=True)
def fixed_clock_and_clean_rows(monkeypatch):
    monkeypatch.setattr(demand_module, "_utcnow", lambda: NOW)
    _created_event_ids.clear()
    with SessionLocal() as db:
        original = db.scalar(
            select(HistoricalBaseline.baseline_score).where(
                HistoricalBaseline.line_id == LINE_ID, HistoricalBaseline.slot_index == SLOT
            )
        )
    yield
    with SessionLocal() as db:
        if _created_event_ids:
            db.execute(delete(InteractionEvent).where(InteractionEvent.id.in_(_created_event_ids)))
        set_baseline(original, db)
    _created_event_ids.clear()


def set_baseline(score: float | None, db=None) -> None:
    """Set the baseline of line 1 / SLOT; None deletes the row (missing baseline)."""
    session = db or SessionLocal()
    try:
        session.execute(
            delete(HistoricalBaseline).where(
                HistoricalBaseline.line_id == LINE_ID, HistoricalBaseline.slot_index == SLOT
            )
        )
        if score is not None:
            session.add(HistoricalBaseline(line_id=LINE_ID, slot_index=SLOT, baseline_score=score))
        session.commit()
    finally:
        if db is None:
            session.close()


def add_event(points: int, seconds_ago: float, *, status: str = "ACCEPTED",
              user_id: int = DEMO_USER, line_id: int = LINE_ID) -> None:
    with SessionLocal() as db:
        row = InteractionEvent(
            user_id=user_id,
            line_id=line_id,
            stop_id=None,
            event_type="LINE_TRACKING",
            dwell_seconds=None,
            status=status,
            points=points,
            server_timestamp=NOW - timedelta(seconds=seconds_ago),
        )
        db.add(row)
        db.flush()
        _created_event_ids.append(row.id)
        db.commit()


def get_demand(headers: dict = AUTH):
    return client.get(URL, headers=headers)


def test_busier_matches_contract_example():
    set_baseline(10.0)
    for points, seconds_ago in [(3, 60), (3, 120), (3, 300), (2, 400), (1, 600), (1, 899)]:
        add_event(points, seconds_ago)

    response = get_demand()

    assert response.status_code == 200
    assert response.json() == {
        "line_id": 1,
        "category": "BUSIER",
        "label": "Busier than usual",
        "current_score": 13,
        "baseline_score": 10.0,
        "ratio": 1.3,
        "window": {"start": "2020-01-06T09:15:00Z", "end": "2020-01-06T09:30:00Z"},
        "calculated_at": "2020-01-06T09:30:00Z",
        "disclaimer": DISCLAIMER,
    }


@pytest.mark.parametrize(
    ("score", "category", "label", "ratio"),
    [
        (0, "QUIETER", "Quieter than usual", 0.0),
        (7, "QUIETER", "Quieter than usual", 0.7),
        (8, "NORMAL", "Normal", 0.8),
        (12, "NORMAL", "Normal", 1.2),
        (13, "BUSIER", "Busier than usual", 1.3),
    ],
)
def test_category_thresholds(score, category, label, ratio):
    set_baseline(10.0)
    if score:
        add_event(score, 30)

    body = get_demand().json()

    assert (body["current_score"], body["category"], body["label"], body["ratio"]) == (
        score, category, label, ratio
    )


@pytest.mark.parametrize("baseline", [None, 0.0])
def test_missing_or_zero_baseline_is_insufficient_data(baseline):
    set_baseline(baseline)
    add_event(3, 30)

    body = get_demand().json()

    assert body["category"] == "INSUFFICIENT_DATA"
    assert body["label"] == "Insufficient reference data"
    assert body["current_score"] == 3
    assert body["baseline_score"] is None
    assert body["ratio"] is None
    assert body["disclaimer"] == DISCLAIMER


def test_ratio_is_rounded_to_two_decimals():
    set_baseline(3.0)
    add_event(1, 30)

    assert get_demand().json()["ratio"] == 0.33


def test_only_accepted_points_inside_the_window_are_counted():
    set_baseline(10.0)
    add_event(3, 30)                        # counted
    add_event(1, 900)                       # exactly at window start -> excluded
    add_event(3, 901)                       # older than 15 minutes -> excluded
    add_event(2, -5)                        # after calculated_at -> excluded
    add_event(0, 10, status="NOT_ELIGIBLE")  # short stop view, 0 points
    add_event(1, 0)                         # exactly at window end -> counted

    assert get_demand().json()["current_score"] == 4


def test_points_of_all_users_are_summed():
    set_baseline(10.0)
    add_event(3, 30, user_id=DEMO_USER)
    add_event(3, 40, user_id=ADMIN_USER)

    assert get_demand().json()["current_score"] == 6


def test_unknown_line_returns_404():
    response = client.get("/api/v1/lines/999/demand", headers=AUTH)

    assert response.status_code == 404
    assert response.json()["error"]["code"] == "NOT_FOUND"


def test_non_integer_line_id_returns_422():
    response = client.get("/api/v1/lines/abc/demand", headers=AUTH)

    assert response.status_code == 422
    assert response.json()["error"]["code"] == "VALIDATION_ERROR"


@pytest.mark.parametrize(
    ("headers", "code"),
    [
        ({}, "TOKEN_MISSING"),
        ({"Authorization": "Bearer not-a-jwt"}, "TOKEN_INVALID"),
    ],
)
def test_requires_a_valid_token(headers, code):
    response = get_demand(headers)

    assert response.status_code == 401
    assert response.json()["error"]["code"] == code


def test_event_posted_through_the_api_is_counted_right_away(monkeypatch):
    """Real clock end to end: POST /events (+3) raises current_score by exactly 3."""
    redis = Redis.from_url(get_settings().redis_url)
    try:
        redis.ping()
    except RedisError:
        pytest.skip("Redis is required (docker compose up -d)")
    keys = (f"cooldown:{DEMO_USER}:LINE:{LINE_ID}", rate_limit_key(DEMO_USER))
    redis.delete(*keys)
    monkeypatch.setattr(demand_module, "_utcnow", lambda: datetime.now(timezone.utc))
    try:
        before = get_demand().json()
        posted = client.post(
            "/api/v1/events", json={"event_type": "LINE_TRACKING", "line_id": LINE_ID}, headers=AUTH
        )
        if posted.json().get("event_id"):
            _created_event_ids.append(posted.json()["event_id"])
        after = get_demand().json()
    finally:
        redis.delete(*keys)

    assert posted.json()["status"] == "ACCEPTED"
    assert after["current_score"] - before["current_score"] == 3
    start = datetime.fromisoformat(after["window"]["start"].replace("Z", "+00:00"))
    end = datetime.fromisoformat(after["window"]["end"].replace("Z", "+00:00"))
    assert end - start == timedelta(minutes=15)
    assert after["calculated_at"] == after["window"]["end"]
