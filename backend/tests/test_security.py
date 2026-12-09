"""Unit tests for #4 that need no database: hashing, JWT, missing/invalid/expired
tokens and the admin role check."""

from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

import jwt
import pytest
from fastapi.testclient import TestClient

from app.api.deps import require_admin
from app.core.config import get_settings
from app.core.errors import ApiError
from app.core.security import (
    create_access_token,
    decode_access_token,
    hash_password,
    verify_password,
)
from app.main import app

client = TestClient(app)


# --- passwords -------------------------------------------------------------

def test_password_is_stored_as_bcrypt_hash_not_plain_text():
    hashed = hash_password("Demo1234!")
    assert hashed != "Demo1234!"
    assert hashed.startswith("$2b$")


def test_verify_password_accepts_correct_and_rejects_wrong_password():
    hashed = hash_password("Demo1234!")
    assert verify_password("Demo1234!", hashed) is True
    assert verify_password("wrong-password", hashed) is False


def test_verify_password_returns_false_for_malformed_hash():
    assert verify_password("Demo1234!", "not-a-bcrypt-hash") is False


# --- tokens ----------------------------------------------------------------

def test_token_contains_user_id_role_and_60_minute_expiry():
    now = datetime(2026, 12, 9, 12, 0, tzinfo=timezone.utc)
    token = create_access_token(7, "admin", now=now)
    raw = jwt.decode(token, options={"verify_signature": False, "verify_exp": False})

    assert raw["sub"] == "7"
    assert raw["role"] == "admin"
    assert raw["exp"] - raw["iat"] == 60 * 60


def test_decode_valid_token_returns_user_id_and_role():
    payload = decode_access_token(create_access_token(7, "user"))
    assert payload.user_id == 7
    assert payload.role == "user"


def test_decode_expired_token_raises_token_expired():
    token = create_access_token(7, "user", now=datetime.now(timezone.utc) - timedelta(hours=2))
    with pytest.raises(ApiError) as error:
        decode_access_token(token)
    assert error.value.status_code == 401
    assert error.value.code == "TOKEN_EXPIRED"


def test_decode_token_signed_with_other_secret_raises_token_invalid():
    forged = jwt.encode(
        {"sub": "1", "role": "admin", "exp": datetime.now(timezone.utc) + timedelta(hours=1)},
        "attacker-secret",
        algorithm=get_settings().jwt_algorithm,
    )
    with pytest.raises(ApiError) as error:
        decode_access_token(forged)
    assert error.value.code == "TOKEN_INVALID"


def test_decode_garbage_token_raises_token_invalid():
    with pytest.raises(ApiError) as error:
        decode_access_token("not-a-jwt")
    assert error.value.code == "TOKEN_INVALID"


# --- protected endpoints reject bad tokens before touching the database ----

def test_me_without_token_returns_401_token_missing():
    response = client.get("/api/v1/auth/me")
    assert response.status_code == 401
    assert response.json()["error"]["code"] == "TOKEN_MISSING"
    assert response.headers["WWW-Authenticate"] == "Bearer"


def test_me_with_non_bearer_scheme_returns_401_token_missing():
    response = client.get("/api/v1/auth/me", headers={"Authorization": "Basic abc"})
    assert response.status_code == 401
    assert response.json()["error"]["code"] == "TOKEN_MISSING"


def test_me_with_garbage_token_returns_401_token_invalid():
    response = client.get("/api/v1/auth/me", headers={"Authorization": "Bearer not-a-jwt"})
    assert response.status_code == 401
    assert response.json()["error"]["code"] == "TOKEN_INVALID"


def test_me_with_expired_token_returns_401_token_expired():
    token = create_access_token(1, "user", now=datetime.now(timezone.utc) - timedelta(hours=2))
    response = client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {token}"})
    assert response.status_code == 401
    assert response.json()["error"]["code"] == "TOKEN_EXPIRED"


def test_lines_without_token_returns_401_token_missing():
    response = client.get("/api/v1/lines")
    assert response.status_code == 401
    assert response.json()["error"]["code"] == "TOKEN_MISSING"


def test_login_with_missing_password_returns_422_validation_error():
    response = client.post("/api/v1/auth/login", json={"email": "demo@demandsense.local"})
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "VALIDATION_ERROR"


# --- admin role ------------------------------------------------------------

def test_require_admin_allows_admin():
    admin = SimpleNamespace(role="admin")
    assert require_admin(admin) is admin


def test_require_admin_rejects_normal_user_with_403_forbidden():
    with pytest.raises(ApiError) as error:
        require_admin(SimpleNamespace(role="user"))
    assert error.value.status_code == 403
    assert error.value.code == "FORBIDDEN"
