def test_health_ok_when_db_and_redis_reachable(make_client):
    response = make_client().get("/api/v1/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok", "checks": {"database": "ok", "redis": "ok"}}


def test_health_degraded_when_redis_down(make_client):
    response = make_client(redis_fail=True).get("/api/v1/health")

    assert response.status_code == 503
    assert response.json()["checks"] == {"database": "ok", "redis": "unavailable"}


def test_health_degraded_when_database_down(make_client):
    response = make_client(db_fail=True).get("/api/v1/health")

    assert response.status_code == 503
    assert response.json()["checks"]["database"] == "unavailable"
