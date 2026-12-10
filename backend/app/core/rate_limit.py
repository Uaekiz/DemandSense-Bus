"""Per-user rate limit for POST /events (NFR-02, #7).

Rule (agreed in the team): at most 60 requests per user per minute. Above that the
API returns 429 RATE_LIMITED with a Retry-After header (API_Contract.md, 1.1).

Implementation: fixed 60-second window in Redis. INCR and EXPIRE run in one Lua
script, so concurrent requests are counted exactly and the key always expires.
"""

import logging

from fastapi import Depends
from redis import Redis
from redis.exceptions import RedisError

from app.api.deps import get_current_user
from app.core.config import get_settings
from app.core.errors import ApiError
from app.core.redis_client import get_redis
from app.models.user import User

logger = logging.getLogger(__name__)

WINDOW_SECONDS = 60

_COUNT_REQUEST = """
local count = redis.call("INCR", KEYS[1])
if count == 1 then
    redis.call("EXPIRE", KEYS[1], ARGV[1])
end
local ttl = redis.call("TTL", KEYS[1])
return {count, ttl}
"""


def rate_limit_key(user_id: int) -> str:
    return f"ratelimit:events:{user_id}"


def enforce_event_rate_limit(
    current_user: User = Depends(get_current_user),
    redis: Redis = Depends(get_redis),
) -> None:
    limit = get_settings().rate_limit_per_minute
    try:
        count, ttl = redis.eval(_COUNT_REQUEST, 1, rate_limit_key(current_user.id), WINDOW_SECONDS)
    except RedisError:
        # Fail open: if Redis is down the request continues. Eligible events are still
        # protected, because CooldownManager then returns 503 COOLDOWN_UNAVAILABLE (NFR-05).
        logger.warning("Rate limit skipped: Redis unavailable")
        return

    if count > limit:
        retry_after = max(int(ttl), 1)
        raise ApiError(
            429,
            "RATE_LIMITED",
            f"Too many requests. Limit is {limit} per minute.",
            {"Retry-After": str(retry_after)},
        )
