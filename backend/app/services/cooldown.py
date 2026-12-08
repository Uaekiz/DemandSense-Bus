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
