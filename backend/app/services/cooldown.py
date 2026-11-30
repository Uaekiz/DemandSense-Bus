from dataclasses import dataclass

from redis import Redis
from redis.exceptions import RedisError

from app.core.errors import ApiError


@dataclass(frozen=True)
class CooldownResult:
    created: bool
    retry_after_seconds: int | None = None


class CooldownManager:
    def __init__(self, redis_client: Redis) -> None:
        self.redis_client = redis_client

    def setCooldown(
        self, *, user_id: int, line_id: int, stop_id: int | None = None
    ) -> CooldownResult:
        """Acquire a 900-second cooldown for an eligible event."""
        target = f"LINE:{line_id}" if stop_id is None else f"STOP:{line_id}:{stop_id}"
        key = f"cooldown:{user_id}:{target}"
        try:
            if self.redis_client.set(key, "1", nx=True, ex=900):
                return CooldownResult(created=True)

            remaining_ms = self.redis_client.pttl(key)
            if remaining_ms == -1:
                raise ApiError(503, "COOLDOWN_UNAVAILABLE", "Cooldown key has no expiry.")
        except RedisError as exc:
            raise ApiError(503, "COOLDOWN_UNAVAILABLE", "Cooldown store is unavailable.") from exc

        # If the key expired between SET and PTTL, the caller may retry immediately.
        retry_after_seconds = max(0, (remaining_ms + 999) // 1000)
        return CooldownResult(created=False, retry_after_seconds=retry_after_seconds)
