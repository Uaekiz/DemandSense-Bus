"""Shared test setup. Tests replace the real DB/Redis with small fakes, so they
run without Docker."""

import pytest
from fastapi.testclient import TestClient

from app.core.redis_client import get_redis
from app.db.session import get_db
from app.main import app


class FakeSession:
    def __init__(self, fail: bool = False):
        self.fail = fail

    def execute(self, *_args, **_kwargs):
        if self.fail:
            raise ConnectionError("database down")

    def close(self):
        pass


class FakeRedis:
    def __init__(self, fail: bool = False):
        self.fail = fail

    def ping(self):
        if self.fail:
            raise ConnectionError("redis down")
        return True


@pytest.fixture
def make_client():
    def _make(db_fail: bool = False, redis_fail: bool = False) -> TestClient:
        app.dependency_overrides[get_db] = lambda: FakeSession(fail=db_fail)
        app.dependency_overrides[get_redis] = lambda: FakeRedis(fail=redis_fail)
        return TestClient(app)

    yield _make
    app.dependency_overrides.clear()
