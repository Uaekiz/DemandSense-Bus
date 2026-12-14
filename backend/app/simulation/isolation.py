"""Fail-closed connection boundary for a disposable simulation worker."""

from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import dataclass, field
from pathlib import Path
from urllib.parse import urlsplit

from redis import Redis
from redis.connection import Connection
from redis.exceptions import RedisError
from redis.backoff import NoBackoff
from redis.retry import Retry
from sqlalchemy import create_engine, event, select, text
from sqlalchemy.engine import make_url
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import NullPool

from app.models.event import InteractionEvent

_FIXTURE_LOCK = 1201431
_CLAIM_KEY = "demandsense:simulation:fixture-used"


class IsolationError(RuntimeError):
    """A safe diagnostic for a fixture that cannot be used."""


@dataclass(frozen=True)
class SimulationTarget:
    database_url: str = field(repr=False)
    redis_url: str = field(repr=False)
    postgres_system_id: str
    redis_run_id: str


def _check_boundary(target: SimulationTarget) -> None:
    # Worker, PostgreSQL and Redis must share a Linux network namespace
    # provisioned with network mode none. The worker has no external interface.
    if {interface.name for interface in Path("/sys/class/net").iterdir()} != {"lo"}:
        raise IsolationError("Simulation requires a loopback-only network namespace.")

    pg = make_url(target.database_url)
    redis = urlsplit(target.redis_url)
    if (
        pg.drivername != "postgresql+psycopg"
        or pg.host != "127.0.0.1"
        or pg.port is None
        or pg.database != "demandsense_simulation"
        or pg.query
        or redis.scheme != "redis"
        or redis.hostname != "127.0.0.1"
        or redis.port is None
        or redis.path != "/0"
        or redis.query
        or redis.fragment
    ):
        raise IsolationError("Unexpected simulation connection settings.")


class _FixtureConnection(Connection):
    """Authenticate and verify the same socket that will execute fixture commands."""

    def __init__(self, *, expected_run_id: str, **kwargs):
        super().__init__(**kwargs)
        self._expected_run_id = expected_run_id
        self._opened = False

    def on_connect(self):
        if self._opened:
            raise RedisError("Redis fixture connection cannot be reopened.")
        self._opened = True
        super().on_connect()
        self.send_command("INFO", "server", check_health=False)
        identity = self.read_response()
        if f"run_id:{self._expected_run_id}" not in identity.splitlines():
            raise RedisError("Redis fixture identity mismatch.")


class _FixtureRedis(Redis):
    _failed = False

    def execute_command(self, *args, **kwargs):
        if self._failed:
            raise IsolationError("The verified Redis fixture connection was lost.")
        try:
            return super().execute_command(*args, **kwargs)
        except RedisError:
            self._failed = True
            # The normal event rate limiter catches RedisError and continues.
            # Use the simulation error so this request aborts before ingestion.
            raise IsolationError("The verified Redis fixture connection failed.") from None


@contextmanager
def open_fixture(
    target: SimulationTarget,
) -> Iterator[tuple[sessionmaker[Session], Redis]]:
    _check_boundary(target)
    engine = create_engine(
        target.database_url, connect_args={"connect_timeout": 3}, poolclass=NullPool
    )

    @event.listens_for(engine, "connect")
    def verify_postgres(connection, _record):
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT current_database(), system_identifier::text FROM pg_control_system()"
            )
            identity = cursor.fetchone()
        connection.rollback()
        if identity != ("demandsense_simulation", target.postgres_system_id):
            raise IsolationError("PostgreSQL identity does not match the disposable fixture.")

    try:
        with _FixtureRedis.from_url(
            target.redis_url,
            connection_class=_FixtureConnection,
            expected_run_id=target.redis_run_id,
            single_connection_client=True,
            decode_responses=True,
            socket_connect_timeout=2,
            socket_timeout=2,
            retry_on_timeout=False,
            retry=Retry(NoBackoff(), 0),
        ) as redis, engine.connect() as guard:
            if not guard.scalar(text("SELECT pg_try_advisory_lock(:key)"), {"key": _FIXTURE_LOCK}):
                raise IsolationError("The simulation fixture is already in use.")
            if guard.scalar(select(InteractionEvent.id).limit(1)) is not None or redis.dbsize():
                raise IsolationError("A fresh simulation fixture is required.")
            # NullPool closes the physical connection and releases the session lock.
            yield sessionmaker(bind=engine, autoflush=False), redis
    finally:
        engine.dispose()


def claim_fixture(redis: Redis) -> None:
    if not redis.set(_CLAIM_KEY, "1", nx=True):
        raise IsolationError("The simulation fixture has already been claimed.")
