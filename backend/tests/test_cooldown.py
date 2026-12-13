from os import getenv
from concurrent.futures import ThreadPoolExecutor
from contextlib import suppress
from shutil import which
from socket import socket
from subprocess import Popen
from time import monotonic, sleep
from unittest.mock import Mock

import pytest
from redis import Redis
from redis.exceptions import ConnectionError

from app.core.errors import ApiError
from app.services.cooldown import CooldownManager, CooldownResult
from app.services.scoring import ScoringEngine



@pytest.fixture
def redis_client():
    """Use an isolated Docker Redis or a temporary local Redis server."""

    test_url = getenv("DEMANDSENSE_TEST_REDIS_URL")

    if test_url:
        # Only allow our dedicated test container and database.
        allowed_url = "redis://127.0.0.1:6380/15"

        if test_url != allowed_url:
            pytest.fail(
                "Only the dedicated Redis test database is allowed."
            )

        client = Redis.from_url(
            test_url,
            decode_responses=True,
        )

        try:
            if not client.ping():
                pytest.fail("Dedicated test Redis is unavailable")

            # Clear only database 15 of the dedicated test Redis.
            client.flushdb()

            yield client

        finally:
            client.flushdb()
            client.close()

        return

    # Original behavior for environments with redis-server installed.
    executable = which("redis-server")

    if executable is None:
        pytest.skip(
            "redis-server is required, or set "
            "DEMANDSENSE_TEST_REDIS_URL"
        )

    with socket() as listener:
        listener.bind(("127.0.0.1", 0))
        port = listener.getsockname()[1]

    with Popen(
        [
            executable,
            "--bind", "127.0.0.1",
            "--port", str(port),
            "--save", "",
        ]
    ) as process:

        client = Redis(
            host="127.0.0.1",
            port=port,
            decode_responses=True,
        )

        try:
            deadline = monotonic() + 5

            while monotonic() < deadline:
                if process.poll() is not None:
                    pytest.fail("Test Redis exited during startup")

                with suppress(ConnectionError):
                    if client.ping():
                        break

                sleep(0.02)

            else:
                pytest.fail("Test Redis did not start")

            yield client

        finally:
            client.close()
            process.terminate()



def test_short_stop_view_skips_redis():
    redis_client = Mock(spec=Redis)
    points = ScoringEngine.calculatePoints("STOP_VIEW", 2.9)

    result = CooldownManager(redis_client).setCooldown(
        user_id=7, line_id=1, eligible_points=points
    )

    assert result == CooldownResult(points=0)
    redis_client.eval.assert_not_called()


def test_stop_view_and_tracking_share_a_line_cap(redis_client):
    manager = CooldownManager(redis_client)
    key = "cooldown:7:LINE:1"

    assert manager.setCooldown(user_id=7, line_id=1, eligible_points=1).points == 1
    assert redis_client.get(key) == "1"
    assert 0 < redis_client.pttl(key) <= 900_000

    # Simulate a second stop view on the line near the end of the window.
    redis_client.pexpire(key, 5_900)
    repeat = manager.setCooldown(user_id=7, line_id=1, eligible_points=1)
    assert repeat.points == 0
    assert 1 <= repeat.retry_after_seconds <= 6
    assert 0 < redis_client.pttl(key) <= 5_900

    upgrade = manager.setCooldown(user_id=7, line_id=1, eligible_points=3)
    assert upgrade == CooldownResult(points=2)
    assert redis_client.get(key) == "3"
    assert 890_000 < redis_client.pttl(key) <= 900_000

    for eligible_points in (1, 3):
        capped = manager.setCooldown(user_id=7, line_id=1, eligible_points=eligible_points)
        assert capped.points == 0
        assert capped.retry_after_seconds is not None

    # Move expiry forward to exercise reopening without waiting 900 seconds.
    redis_client.pexpireat(key, 1)
    assert manager.setCooldown(user_id=7, line_id=1, eligible_points=3).points == 3


def test_other_users_and_lines_have_separate_caps(redis_client):
    manager = CooldownManager(redis_client)

    assert manager.setCooldown(user_id=7, line_id=1, eligible_points=3).points == 3
    assert manager.setCooldown(user_id=7, line_id=2, eligible_points=1).points == 1
    assert manager.setCooldown(user_id=8, line_id=1, eligible_points=1).points == 1


@pytest.mark.parametrize(
    ("eligible_scores", "expected_total"),
    [([1] * 32, 1), ([3] * 32, 3), ([1, 3] * 16, 3)],
)
def test_concurrent_events_share_the_cap(redis_client, eligible_scores, expected_total):
    manager = CooldownManager(redis_client)

    def award(points):
        return manager.setCooldown(user_id=7, line_id=1, eligible_points=points).points

    with ThreadPoolExecutor(max_workers=8) as pool:
        awarded = list(pool.map(award, eligible_scores))

    assert sum(awarded) == expected_total


@pytest.mark.parametrize(("remaining_ms", "expected_seconds"), [(1001, 2), (1, 1)])
def test_retry_after_rounds_up(remaining_ms, expected_seconds):
    redis_client = Mock(spec=Redis)
    redis_client.eval.return_value = [0, remaining_ms]

    result = CooldownManager(redis_client).setCooldown(
        user_id=7, line_id=1, eligible_points=1
    )

    assert result == CooldownResult(points=0, retry_after_seconds=expected_seconds)


def test_redis_failure_prevents_scoring():
    redis_client = Mock(spec=Redis)
    redis_client.eval.side_effect = ConnectionError("offline")

    with pytest.raises(ApiError) as error:
        CooldownManager(redis_client).setCooldown(user_id=7, line_id=1, eligible_points=3)

    assert error.value.status_code == 503
    assert error.value.code == "COOLDOWN_UNAVAILABLE"


@pytest.mark.parametrize(("value", "expiry"), [("1", None), ("2", 900)])
def test_invalid_redis_state_prevents_scoring(redis_client, value, expiry):
    redis_client.set("cooldown:7:LINE:1", value, ex=expiry)

    with pytest.raises(ApiError) as error:
        CooldownManager(redis_client).setCooldown(user_id=7, line_id=1, eligible_points=3)

    assert error.value.status_code == 503
    assert error.value.code == "COOLDOWN_UNAVAILABLE"

def test_cooldown_boundary_899_vs_900_seconds(redis_client):
    """A contribution is blocked before expiry and allowed after expiry."""

    manager = CooldownManager(redis_client)

    user_id = 901
    line_id = 1
    key = f"cooldown:{user_id}:LINE:{line_id}"

    # First eligible event starts the 900-second cooldown.
    first = manager.setCooldown(
        user_id=user_id,
        line_id=line_id,
        eligible_points=1,
    )

    assert first.points == 1
    assert redis_client.get(key) == "1"

    # Simulate 899 seconds elapsed: 1 second remains.
    assert redis_client.pexpire(key, 1000)

    before_expiry = manager.setCooldown(
        user_id=user_id,
        line_id=line_id,
        eligible_points=1,
    )

    assert before_expiry.points == 0
    assert before_expiry.retry_after_seconds == 1

    # Simulate the key having expired at 900 seconds.
    redis_client.delete(key)

    after_expiry = manager.setCooldown(
        user_id=user_id,
        line_id=line_id,
        eligible_points=1,
    )

    assert after_expiry.points == 1
    assert redis_client.get(key) == "1"
    assert 0 < redis_client.ttl(key) <= 900


def test_ineligible_stop_view_does_not_refresh_cooldown(redis_client):
    """A stop view shorter than 3 seconds must not refresh Redis TTL."""

    manager = CooldownManager(redis_client)

    user_id = 902
    line_id = 1
    key = f"cooldown:{user_id}:LINE:{line_id}"

    first = manager.setCooldown(
        user_id=user_id,
        line_id=line_id,
        eligible_points=1,
    )

    assert first.points == 1

    # Simulate an existing cooldown with 30 seconds remaining.
    assert redis_client.pexpire(key, 30_000)

    ttl_before = redis_client.pttl(key)

    # 2.999 seconds is below the eligibility threshold.
    points = ScoringEngine.calculatePoints(
        "STOP_VIEW",
        2.999,
    )

    assert points == 0

    result = manager.setCooldown(
        user_id=user_id,
        line_id=line_id,
        eligible_points=points,
    )

    assert result.points == 0
    assert redis_client.get(key) == "1"

    ttl_after = redis_client.pttl(key)

    # The cooldown must not restart from 900 seconds.
    assert 0 < ttl_after <= ttl_before
