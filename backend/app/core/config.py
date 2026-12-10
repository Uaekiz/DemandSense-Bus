"""Application settings, read from environment variables or backend/.env."""

from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    app_name: str = "DemandSense Bus API"
    api_prefix: str = "/api/v1"

    database_url: str = "postgresql+psycopg://demandsense:demandsense@localhost:5432/demandsense"
    redis_url: str = "redis://localhost:6379/0"

    jwt_secret: str = "change-me-local-dev-secret"
    jwt_algorithm: str = "HS256"
    jwt_expire_minutes: int = 60

    # NFR-02 rate limit for POST /events: requests per user per 60-second window (#7)
    rate_limit_per_minute: int = 60

    app_timezone: str = "Europe/Istanbul"


@lru_cache
def get_settings() -> Settings:
    return Settings()
