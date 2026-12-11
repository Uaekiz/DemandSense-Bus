"""Access control, rate-limit abuse, and concurrent cooldown tests (#18 / WBS 7.1).

Complements test_security.py, test_auth.py, and test_events.py by verifying:
- Full unauthorized-access matrix across every protected endpoint (AC6, FR-03)
- Token tampering, alg=none rejection, and DB-backed admin role enforcement (NFR-01)
- Concurrent rate-limit bursts, read-endpoint isolation, invalid-payload abuse,
  and window recovery (NFR-02, AC6)
- Stop-view-only, upgrade (+1 -> +2), line-tracking-only, multi-user concurrent
  cooldown isolation, and TTL expiry recovery (AC3, NFR-04)

Requires: docker compose up -d, alembic upgrade head, python -m app.db.seed
"""

import base64
import json
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

import jwt
import pytest
from fastapi.security import HTTPAuthorizationCredentials
from fastapi.testclient import TestClient
from redis import Redis
from redis.exceptions import RedisError
from sqlalchemy import delete, func, select

from app.api.deps import get_current_user, require_admin
from app.core.config import get_settings
from app.core.errors import ApiError
from app.core.rate_limit import rate_limit_key
from app.core.security import create_access_token
from app.db.session import SessionLocal
from app.main import app
from app.models.event import InteractionEvent

USER_ID = 1   # seeded demo user (role='user')
ADMIN_ID = 2  # seeded admin user (role='admin')
LINE_ID = 1   # pilot line 19K

USER_COOLDOWN_KEY = f"cooldown:{USER_ID}:LINE:{LINE_ID}"
ADMIN_COOLDOWN_KEY = f"cooldown:{ADMIN_ID}:LINE:{LINE_ID}"

USER_AUTH = {"Authorization": f"Bearer {create_access_token(USER_ID, 'user')}"}
ADMIN_AUTH = {"Authorization": f"Bearer {create_access_token(ADMIN_ID, 'admin')}"}

LINE_TRACKING = {"event_type": "LINE_TRACKING", "line_id": LINE_ID}

PROTECTED_ENDPOINTS = [
    ("GET", "/api/v1/auth/me", None),
    ("GET", "/api/v1/lines", None),
    ("GET", "/api/v1/lines/1", None),
    ("GET", "/api/v1/lines/1/demand", None),
    ("POST", "/api/v1/events", LINE_TRACKING),
]

client = TestClient(app)


@dataclass(frozen=True)
class AbuseTestState:
    redis: Redis
    last_event_id: int

    def total_points(self, user_id: int) -> int:
        with SessionLocal() as db:
            return db.scalar(
                select(func.coalesce(func.sum(InteractionEvent.points), 0)).where(
                    InteractionEvent.id > self.last_event_id,
                    InteractionEvent.user_id == user_id,
                    InteractionEvent.line_id == LINE_ID,
                    InteractionEvent.status == "ACCEPTED",
                )
            )


def _redis() -> Redis:
    return Redis.from_url(get_settings().redis_url, decode_responses=True)


def _stop_view(stop_id: int = 101, dwell: float = 4.0) -> dict:
    return {
        "event_type": "STOP_VIEW",
        "line_id": LINE_ID,
        "stop_id": stop_id,
        "dwell_seconds": dwell,
    }


def _b64url(data: dict) -> str:
    raw = json.dumps(data, separators=(",", ":")).encode("utf-8")
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def _forged_token(user_id: int = 1, role: str = "admin") -> str:
    return jwt.encode(
        {
            "sub": str(user_id),
            "role": role,
            "exp": datetime.now(timezone.utc) + timedelta(hours=1),
        },
        "wrong-attacker-secret",
        algorithm=get_settings().jwt_algorithm,
    )


def _expired_token(user_id: int = 1, role: str = "user") -> str:
    return create_access_token(
        user_id, role, now=datetime.now(timezone.utc) - timedelta(hours=2)
    )


def _tampered_role_token() -> str:
    """Take a valid user token and modify its payload to claim admin without re-signing."""
    header, _, signature = create_access_token(USER_ID, "user").split(".")
    forged_payload = _b64url(
        {
            "sub": str(USER_ID),
            "role": "admin",
            "exp": int((datetime.now(timezone.utc) + timedelta(hours=1)).timestamp()),
        }
    )
    return f"{header}.{forged_payload}.{signature}"


def _none_alg_token() -> str:
    header = _b64url({"alg": "none", "typ": "JWT"})
    payload = _b64url(
        {
            "sub": str(USER_ID),
            "role": "admin",
            "exp": int((datetime.now(timezone.utc) + timedelta(hours=1)).timestamp()),
        }
    )
    return f"{header}.{payload}."


@pytest.fixture
def abuse_state():
    """Reset Redis cooldown/rate-limit keys and remove DB events created during each test."""
    redis = _redis()
    try:
        redis.ping()
    except RedisError:
        pytest.skip("Redis is required (docker compose up -d)")

    keys = (
        USER_COOLDOWN_KEY,
        ADMIN_COOLDOWN_KEY,
        rate_limit_key(USER_ID),
        rate_limit_key(ADMIN_ID),
    )
    redis.delete(*keys)

    with SessionLocal() as db:
        last_id = db.scalar(select(func.coalesce(func.max(InteractionEvent.id), 0)))

    yield AbuseTestState(redis=redis, last_event_id=last_id)

    redis.delete(*keys)
    with SessionLocal() as db:
        db.execute(delete(InteractionEvent).where(InteractionEvent.id > last_id))
        db.commit()


# =============================================================================
# 1. Access Control & Token Abuse (AC6, FR-03, NFR-01)
# =============================================================================


@pytest.mark.parametrize(("method", "path", "body"), PROTECTED_ENDPOINTS)
@pytest.mark.parametrize(
    ("headers", "expected_code"),
    [
        ({}, "TOKEN_MISSING"),
        ({"Authorization": "Basic ZGVtbzpkZW1v"}, "TOKEN_MISSING"),
        ({"Authorization": "Bearer "}, "TOKEN_MISSING"),
        ({"Authorization": "Bearer not.a.valid.jwt"}, "TOKEN_INVALID"),
        ({"Authorization": f"Bearer {_forged_token()}"}, "TOKEN_INVALID"),
        ({"Authorization": f"Bearer {_tampered_role_token()}"}, "TOKEN_INVALID"),
        ({"Authorization": f"Bearer {_none_alg_token()}"}, "TOKEN_INVALID"),
        ({"Authorization": f"Bearer {_expired_token()}"}, "TOKEN_EXPIRED"),
    ],
)
def test_all_protected_endpoints_reject_bad_or_missing_tokens(
    method, path, body, headers, expected_code
):
    response = client.request(method, path, json=body, headers=headers)

    assert response.status_code == 401
    assert response.json()["error"]["code"] == expected_code
    assert response.headers.get("WWW-Authenticate") == "Bearer"


@pytest.mark.parametrize(("method", "path", "body"), PROTECTED_ENDPOINTS)
def test_deleted_or_unknown_user_token_is_rejected_everywhere(method, path, body):
    ghost_token = create_access_token(999999, "user")
    response = client.request(
        method, path, json=body, headers={"Authorization": f"Bearer {ghost_token}"}
    )

    assert response.status_code == 401
    assert response.json()["error"]["code"] == "TOKEN_INVALID"


def test_admin_guard_uses_database_role_not_jwt_role_claim():
    """Even if a signed token carries role='admin' for user 1, DB role='user' must win."""
    elevated_claim_token = create_access_token(USER_ID, "admin")
    creds = HTTPAuthorizationCredentials(scheme="Bearer", credentials=elevated_claim_token)

    with SessionLocal() as db:
        loaded_user = get_current_user(credentials=creds, db=db)

    assert loaded_user.id == USER_ID
    assert loaded_user.role == "user"
    with pytest.raises(ApiError) as exc:
        require_admin(loaded_user)
    assert exc.value.status_code == 403
    assert exc.value.code == "FORBIDDEN"


def test_admin_guard_allows_seeded_admin_from_database():
    admin_token = create_access_token(ADMIN_ID, "admin")
    creds = HTTPAuthorizationCredentials(scheme="Bearer", credentials=admin_token)

    with SessionLocal() as db:
        loaded_admin = get_current_user(credentials=creds, db=db)

    assert require_admin(loaded_admin).id == ADMIN_ID


# =============================================================================
# 2. Rate Limit Enforcement & Abuse Scenarios (NFR-02, AC6)
# =============================================================================


def test_unauthenticated_event_requests_do_not_consume_user_rate_limit(
    abuse_state, monkeypatch
):
    monkeypatch.setattr(get_settings(), "rate_limit_per_minute", 2)

    for headers in (
        {},
        {"Authorization": "Bearer invalid"},
        {"Authorization": f"Bearer {_expired_token(USER_ID)}"},
    ):
        resp = client.post("/api/v1/events", json=LINE_TRACKING, headers=headers)
        assert resp.status_code == 401

    assert abuse_state.redis.get(rate_limit_key(USER_ID)) is None
    assert client.post("/api/v1/events", json=_stop_view(dwell=1.0), headers=USER_AUTH).status_code == 200
    assert client.post("/api/v1/events", json=_stop_view(dwell=1.0), headers=USER_AUTH).status_code == 200
    assert client.post("/api/v1/events", json=_stop_view(dwell=1.0), headers=USER_AUTH).status_code == 429


def test_concurrent_rate_limit_burst_enforces_exact_cap(abuse_state, monkeypatch):
    limit = 5
    total_requests = 15
    monkeypatch.setattr(get_settings(), "rate_limit_per_minute", limit)

    def send(_: int):
        return client.post("/api/v1/events", json=_stop_view(dwell=1.0), headers=USER_AUTH)

    with ThreadPoolExecutor(max_workers=10) as pool:
        responses = list(pool.map(send, range(total_requests)))

    ok_responses = [r for r in responses if r.status_code == 200]
    limited_responses = [r for r in responses if r.status_code == 429]

    assert len(ok_responses) == limit
    assert len(limited_responses) == total_requests - limit
    for resp in limited_responses:
        assert resp.json()["error"]["code"] == "RATE_LIMITED"
        assert 1 <= int(resp.headers["Retry-After"]) <= 60


def test_rate_limited_request_does_not_award_points_or_create_cooldown(
    abuse_state, monkeypatch
):
    monkeypatch.setattr(get_settings(), "rate_limit_per_minute", 2)

    # Exhaust quota using 0-point NOT_ELIGIBLE requests so cooldown remains empty
    for _ in range(2):
        resp = client.post("/api/v1/events", json=_stop_view(dwell=1.0), headers=USER_AUTH)
        assert resp.status_code == 200
        assert resp.json()["status"] == "NOT_ELIGIBLE"

    blocked = client.post("/api/v1/events", json=LINE_TRACKING, headers=USER_AUTH)

    assert blocked.status_code == 429
    assert blocked.json()["error"]["code"] == "RATE_LIMITED"
    assert abuse_state.redis.get(USER_COOLDOWN_KEY) is None
    assert abuse_state.total_points(USER_ID) == 0


def test_invalid_business_event_spam_counts_toward_rate_limit(abuse_state, monkeypatch):
    monkeypatch.setattr(get_settings(), "rate_limit_per_minute", 2)
    invalid_payload = {"event_type": "STOP_VIEW", "line_id": LINE_ID, "dwell_seconds": 4.0}

    for _ in range(2):
        resp = client.post("/api/v1/events", json=invalid_payload, headers=USER_AUTH)
        assert resp.status_code == 400
        assert resp.json()["error"]["code"] == "INVALID_EVENT"

    blocked = client.post("/api/v1/events", json=LINE_TRACKING, headers=USER_AUTH)
    assert blocked.status_code == 429
    assert blocked.json()["error"]["code"] == "RATE_LIMITED"


def test_event_rate_limit_does_not_block_read_endpoints(abuse_state, monkeypatch):
    monkeypatch.setattr(get_settings(), "rate_limit_per_minute", 1)

    assert client.post("/api/v1/events", json=_stop_view(dwell=1.0), headers=USER_AUTH).status_code == 200
    assert client.post("/api/v1/events", json=_stop_view(dwell=1.0), headers=USER_AUTH).status_code == 429

    for path in ("/api/v1/auth/me", "/api/v1/lines", "/api/v1/lines/1", "/api/v1/lines/1/demand"):
        assert client.get(path, headers=USER_AUTH).status_code == 200


def test_rate_limit_resets_after_window_expires(abuse_state, monkeypatch):
    monkeypatch.setattr(get_settings(), "rate_limit_per_minute", 1)

    assert client.post("/api/v1/events", json=_stop_view(dwell=1.0), headers=USER_AUTH).status_code == 200
    assert client.post("/api/v1/events", json=_stop_view(dwell=1.0), headers=USER_AUTH).status_code == 429

    # Fast-forward the 60-second fixed window in Redis
    abuse_state.redis.pexpire(rate_limit_key(USER_ID), 100)
    time.sleep(0.2)

    recovered = client.post("/api/v1/events", json=_stop_view(dwell=1.0), headers=USER_AUTH)
    assert recovered.status_code == 200


# =============================================================================
# 3. Concurrent Cooldown & Multi-User Isolation (AC3, NFR-04)
# =============================================================================


def test_concurrent_stop_views_across_all_19k_stops_award_at_most_one_point(abuse_state):
    """20 concurrent STOP_VIEW requests across stops 100..104 must yield exactly +1 total."""
    payloads = [_stop_view(stop_id=100 + (i % 5), dwell=5.0) for i in range(20)]

    def send(payload: dict):
        return client.post("/api/v1/events", json=payload, headers=USER_AUTH)

    with ThreadPoolExecutor(max_workers=10) as pool:
        responses = list(pool.map(send, payloads))

    assert all(r.status_code == 200 for r in responses)
    bodies = [r.json() for r in responses]
    accepted = [b for b in bodies if b["status"] == "ACCEPTED"]
    suppressed = [b for b in bodies if b["status"] == "SUPPRESSED_COOLDOWN"]

    assert len(accepted) == 1
    assert accepted[0]["points"] == 1
    assert len(suppressed) == 19
    assert all(b["points"] == 0 and b["event_id"] is None for b in suppressed)
    assert all(0 < b["retry_after_seconds"] <= 900 for b in suppressed)
    assert abuse_state.redis.get(USER_COOLDOWN_KEY) == "1"
    assert abuse_state.total_points(USER_ID) == 1


def test_concurrent_line_tracking_upgrades_after_stop_view_award_at_most_plus_two(abuse_state):
    """After a +1 STOP_VIEW, 20 concurrent LINE_TRACKING requests must add exactly +2 once."""
    first = client.post("/api/v1/events", json=_stop_view(stop_id=101), headers=USER_AUTH)
    assert first.status_code == 200
    assert first.json()["points"] == 1

    def send(_: int):
        return client.post("/api/v1/events", json=LINE_TRACKING, headers=USER_AUTH)

    with ThreadPoolExecutor(max_workers=10) as pool:
        responses = list(pool.map(send, range(20)))

    assert all(r.status_code == 200 for r in responses)
    bodies = [r.json() for r in responses]
    accepted = [b for b in bodies if b["status"] == "ACCEPTED"]
    suppressed = [b for b in bodies if b["status"] == "SUPPRESSED_COOLDOWN"]

    assert len(accepted) == 1
    assert accepted[0]["points"] == 2
    assert len(suppressed) == 19
    assert abuse_state.redis.get(USER_COOLDOWN_KEY) == "3"
    assert abuse_state.total_points(USER_ID) == 3


def test_concurrent_direct_line_tracking_awards_three_once(abuse_state):
    """20 concurrent LINE_TRACKING requests from cold state must yield exactly one +3."""
    def send(_: int):
        return client.post("/api/v1/events", json=LINE_TRACKING, headers=USER_AUTH)

    with ThreadPoolExecutor(max_workers=10) as pool:
        responses = list(pool.map(send, range(20)))

    assert all(r.status_code == 200 for r in responses)
    bodies = [r.json() for r in responses]
    accepted = [b for b in bodies if b["status"] == "ACCEPTED"]
    suppressed = [b for b in bodies if b["status"] == "SUPPRESSED_COOLDOWN"]

    assert len(accepted) == 1
    assert accepted[0]["points"] == 3
    assert len(suppressed) == 19
    assert abuse_state.redis.get(USER_COOLDOWN_KEY) == "3"
    assert abuse_state.total_points(USER_ID) == 3


def test_concurrent_multi_user_requests_are_isolated_per_user(abuse_state):
    """User 1 and User 2 hitting 19K simultaneously each get their own independent cap of 3."""
    tasks = (
        [(USER_AUTH, _stop_view(stop_id=100 + (i % 5))) for i in range(8)]
        + [(USER_AUTH, LINE_TRACKING) for _ in range(8)]
        + [(ADMIN_AUTH, _stop_view(stop_id=100 + (i % 5))) for i in range(8)]
        + [(ADMIN_AUTH, LINE_TRACKING) for _ in range(8)]
    )

    def send(item: tuple[dict, dict]):
        headers, payload = item
        return client.post("/api/v1/events", json=payload, headers=headers)

    with ThreadPoolExecutor(max_workers=12) as pool:
        responses = list(pool.map(send, tasks))

    assert all(r.status_code == 200 for r in responses)
    assert abuse_state.total_points(USER_ID) == 3
    assert abuse_state.total_points(ADMIN_ID) == 3
    assert abuse_state.redis.get(USER_COOLDOWN_KEY) == "3"
    assert abuse_state.redis.get(ADMIN_COOLDOWN_KEY) == "3"


def test_cooldown_expiry_allows_new_eligible_event(abuse_state):
    """Once the 900s cooldown key expires in Redis, a new eligible event is accepted (AC3)."""
    first = client.post("/api/v1/events", json=_stop_view(stop_id=101), headers=USER_AUTH).json()
    assert (first["status"], first["points"]) == ("ACCEPTED", 1)

    suppressed = client.post("/api/v1/events", json=_stop_view(stop_id=102), headers=USER_AUTH).json()
    assert suppressed["status"] == "SUPPRESSED_COOLDOWN"

    # Fast-forward the 900-second cooldown window in Redis
    abuse_state.redis.pexpire(USER_COOLDOWN_KEY, 100)
    time.sleep(0.2)

    after_expiry = client.post("/api/v1/events", json=_stop_view(stop_id=102), headers=USER_AUTH).json()
    assert (after_expiry["status"], after_expiry["points"]) == ("ACCEPTED", 1)
    assert abuse_state.total_points(USER_ID) == 2