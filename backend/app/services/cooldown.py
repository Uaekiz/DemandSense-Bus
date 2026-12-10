from dataclasses import dataclass

from redis import Redis
from redis.exceptions import RedisError

from app.core.errors import ApiError


COOLDOWN_SECONDS = 900

_AWARD_POINTS = """
local stored = redis.call("GET", KEYS[1])
local current = 0
local remaining_ms = 0
if stored then
    current = tonumber(stored)
    remaining_ms = redis.call("PTTL", KEYS[1])
    if (current ~= 1 and current ~= 3) or remaining_ms < 0 then
        return redis.error_reply("Invalid scoring cooldown state")
    end
end

local eligible = tonumber(ARGV[1])
if eligible <= current then
    return {0, remaining_ms}
end

redis.call("SET", KEYS[1], eligible, "EX", ARGV[2])
return {eligible - current, 0}
"""


# Undo an award when the event could not be saved. Only reverts if the key still holds
# the value this award wrote, so a concurrent change is never overwritten.
_RELEASE_POINTS = """
local stored = redis.call("GET", KEYS[1])
if not stored or tonumber(stored) ~= tonumber(ARGV[1]) then
    return 0
end
local previous = tonumber(ARGV[2])
if previous == 0 then
    redis.call("DEL", KEYS[1])
else
    redis.call("SET", KEYS[1], previous, "KEEPTTL")
end
return 1
"""


@dataclass(frozen=True)
class CooldownResult:
    points: int
    retry_after_seconds: int | None = None


class CooldownManager:
    def __init__(self, redis_client: Redis) -> None:
        self.redis_client = redis_client

    def setCooldown(
        self, *, user_id: int, line_id: int, eligible_points: int
    ) -> CooldownResult:
        """Award the event's delta using the base score from ScoringEngine."""
        if eligible_points == 0:
            return CooldownResult(points=0)
        if eligible_points not in (1, 3):
            raise ValueError("Eligible points must be 0, 1, or 3")

        key = f"cooldown:{user_id}:LINE:{line_id}"
        try:
            points, remaining_ms = self.redis_client.eval(
                _AWARD_POINTS, 1, key, eligible_points, COOLDOWN_SECONDS
            )
        except RedisError as exc:
            raise ApiError(503, "COOLDOWN_UNAVAILABLE", "Cooldown store is unavailable.") from exc

        if points:
            return CooldownResult(points=points)
        return CooldownResult(points=0, retry_after_seconds=(remaining_ms + 999) // 1000)

    def releaseCooldown(self, *, user_id: int, line_id: int, awarded_points: int) -> bool:
        """Revert setCooldown when the awarded event could not be stored (#7).

        The previous state follows from the awarded delta: +1 or +3 came from no key,
        +2 upgraded a stored 1 to 3. Returns True if Redis was reverted.
        """
        if awarded_points == 2:
            awarded_value, previous_value = 3, 1
        elif awarded_points in (1, 3):
            awarded_value, previous_value = awarded_points, 0
        else:
            raise ValueError("Awarded points must be 1, 2, or 3")

        key = f"cooldown:{user_id}:LINE:{line_id}"
        return bool(
            self.redis_client.eval(_RELEASE_POINTS, 1, key, awarded_value, previous_value)
        )
