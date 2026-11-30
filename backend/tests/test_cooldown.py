from unittest.mock import Mock

import pytest
from redis import Redis
from redis.exceptions import ConnectionError

from app.core.errors import ApiError
from app.services.cooldown import CooldownManager, CooldownResult


@pytest.mark.parametrize(
    ("line_id", "stop_id", "key"),
    [
        (1, 101, "cooldown:7:STOP:1:101"),
        (2, 101, "cooldown:7:STOP:2:101"),
        (1, None, "cooldown:7:LINE:1"),
    ],
)
def test_new_cooldown_is_created_atomically(line_id, stop_id, key):
    redis_client = Mock(spec=Redis)
    redis_client.set.return_value = True

    result = CooldownManager(redis_client).setCooldown(
        user_id=7, line_id=line_id, stop_id=stop_id
    )

    assert result == CooldownResult(created=True)
    redis_client.set.assert_called_once_with(key, "1", nx=True, ex=900)
    redis_client.pttl.assert_not_called()


@pytest.mark.parametrize(("remaining_ms", "expected_seconds"), [(1001, 2), (1, 1), (-2, 0)])
def test_existing_cooldown_returns_remaining_seconds(remaining_ms, expected_seconds):
    redis_client = Mock(spec=Redis)
    redis_client.set.return_value = None
    redis_client.pttl.return_value = remaining_ms

    result = CooldownManager(redis_client).setCooldown(user_id=7, line_id=1)

    assert result == CooldownResult(created=False, retry_after_seconds=expected_seconds)
    redis_client.set.assert_called_once_with("cooldown:7:LINE:1", "1", nx=True, ex=900)
    redis_client.pttl.assert_called_once_with("cooldown:7:LINE:1")


@pytest.mark.parametrize("failing_command", ["set", "pttl"])
def test_redis_failure_prevents_scoring(failing_command):
    redis_client = Mock(spec=Redis)
    redis_client.set.return_value = None
    getattr(redis_client, failing_command).side_effect = ConnectionError("offline")

    with pytest.raises(ApiError) as error:
        CooldownManager(redis_client).setCooldown(user_id=7, line_id=1)

    assert error.value.status_code == 503
    assert error.value.code == "COOLDOWN_UNAVAILABLE"


def test_cooldown_without_expiry_is_unavailable():
    redis_client = Mock(spec=Redis)
    redis_client.set.return_value = None
    redis_client.pttl.return_value = -1

    with pytest.raises(ApiError) as error:
        CooldownManager(redis_client).setCooldown(user_id=7, line_id=1)

    assert error.value.status_code == 503
    assert error.value.code == "COOLDOWN_UNAVAILABLE"
