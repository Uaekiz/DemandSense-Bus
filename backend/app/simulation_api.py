"""Optional API entry point. The normal app leaves simulation dispatch disabled."""

from app.api.v1.endpoints.admin import get_simulation_worker_provider
from app.main import app
from app.simulation.provider import LocalSimulationProvider


app.dependency_overrides[get_simulation_worker_provider] = LocalSimulationProvider.from_environment
