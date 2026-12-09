"""Integration tests for #4 against the seeded database (demo/admin accounts).

Requires: docker compose up -d, alembic upgrade head, python -m app.db.seed
"""

from fastapi.testclient import TestClient

from app.core.security import create_access_token
from app.main import app

client = TestClient(app)

DEMO = {"email": "demo@demandsense.local", "password": "Demo1234!"}
ADMIN = {"email": "admin@demandsense.local", "password": "Admin1234!"}


def _login(credentials: dict) -> dict:
    response = client.post("/api/v1/auth/login", json=credentials)
    assert response.status_code == 200, response.text
    return response.json()


def test_login_with_demo_account_returns_contract_response():
    body = _login(DEMO)

    assert body["token_type"] == "bearer"
    assert body["expires_in"] == 3600
    assert isinstance(body["access_token"], str) and body["access_token"]
    assert body["user"] == {
        "id": 1,
        "email": "demo@demandsense.local",
        "display_name": "Demo User",
        "role": "user",
    }


def test_login_email_is_case_and_space_insensitive():
    body = _login({"email": "  Demo@DemandSense.local ", "password": "Demo1234!"})
    assert body["user"]["id"] == 1


def test_login_with_wrong_password_returns_401_invalid_credentials():
    response = client.post("/api/v1/auth/login", json={**DEMO, "password": "wrong"})
    assert response.status_code == 401
    assert response.json() == {
        "error": {"code": "INVALID_CREDENTIALS", "message": "Email or password is incorrect."}
    }


def test_login_with_unknown_email_returns_same_401_as_wrong_password():
    response = client.post(
        "/api/v1/auth/login", json={"email": "nobody@demandsense.local", "password": "Demo1234!"}
    )
    assert response.status_code == 401
    assert response.json()["error"]["code"] == "INVALID_CREDENTIALS"


def test_me_returns_the_user_of_the_token():
    token = _login(DEMO)["access_token"]
    response = client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {token}"})

    assert response.status_code == 200
    assert response.json() == {
        "id": 1,
        "email": "demo@demandsense.local",
        "display_name": "Demo User",
        "role": "user",
    }


def test_admin_login_returns_admin_role():
    body = _login(ADMIN)
    assert body["user"]["role"] == "admin"


def test_token_for_deleted_or_unknown_user_returns_401_token_invalid():
    token = create_access_token(999999, "user")
    response = client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {token}"})
    assert response.status_code == 401
    assert response.json()["error"]["code"] == "TOKEN_INVALID"


def test_lines_accept_valid_token():
    token = _login(DEMO)["access_token"]
    response = client.get("/api/v1/lines", headers={"Authorization": f"Bearer {token}"})
    assert response.status_code == 200
    assert response.json()["items"][0]["code"] == "19K"
