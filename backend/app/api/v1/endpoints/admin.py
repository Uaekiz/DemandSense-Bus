"""Protected entry point for an isolated simulation worker."""

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from redis.exceptions import RedisError

from app.api.deps import require_admin
from app.core.config import get_settings
from app.core.errors import ApiError
from app.core.rate_limit import WINDOW_SECONDS, _COUNT_REQUEST
from app.core.redis_client import get_redis
from app.models.user import User
from app.schemas.admin import AdminSimulationRequest, AdminSimulationResponse, ScenarioName
from app.services.admin import AdminSimulationService, SimulationWorkerProvider


class ErrorDetail(BaseModel):
    code: str
    message: str


class ErrorResponse(BaseModel):
    error: ErrorDetail


router = APIRouter(prefix="/admin", tags=["admin"])


def get_simulation_worker_provider() -> SimulationWorkerProvider | None:
    """Default to unavailable until a trusted provider is wired in."""
    return None


def _enforce_rate_limit(admin_id: int) -> None:
    limit = get_settings().rate_limit_per_minute
    try:
        count, ttl = get_redis().eval(
            _COUNT_REQUEST, 1, f"ratelimit:admin:scenarios:{admin_id}", WINDOW_SECONDS
        )
    except (RedisError, ValueError):
        raise ApiError(503, "RATE_LIMIT_UNAVAILABLE", "Simulation rate limit is unavailable.") from None
    if count > limit:
        raise ApiError(
            429, "RATE_LIMITED", f"Too many requests. Limit is {limit} per minute.",
            {"Retry-After": str(max(int(ttl), 1))},
        )


@router.post(
    "/scenarios/{name}/run",
    response_model=AdminSimulationResponse,
    responses={
        401: {"model": ErrorResponse, "description": "Bearer token missing or invalid"},
        403: {"model": ErrorResponse, "description": "Admin role required"},
        422: {"model": ErrorResponse, "description": "Invalid simulation request"},
        429: {"model": ErrorResponse, "description": "Admin rate limit exceeded"},
        503: {"model": ErrorResponse, "description": "Simulation unavailable or unsuccessful"},
    },
)
def run_scenario(
    name: ScenarioName,
    body: AdminSimulationRequest,
    admin: User = Depends(require_admin),
    provider: SimulationWorkerProvider | None = Depends(get_simulation_worker_provider),
) -> AdminSimulationResponse:
    if name != body.scenario:
        raise ApiError(422, "VALIDATION_ERROR", "Path scenario must match body scenario.")
    if provider is not None:
        _enforce_rate_limit(admin.id)
    return AdminSimulationService(provider).run(body)
