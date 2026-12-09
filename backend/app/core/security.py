"""Password hashing (bcrypt) and JWT access tokens (#4).

Contract rules (API_Contract.md, section 2):
- JWT payload: sub (user id), role, exp. Lifetime from settings (60 minutes).
- No refresh token; an expired token returns 401 TOKEN_EXPIRED.
"""

from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

import bcrypt
import jwt

from app.core.config import get_settings
from app.core.errors import ApiError


def hash_password(plain_password: str) -> str:
    return bcrypt.hashpw(plain_password.encode("utf-8"), bcrypt.gensalt()).decode("utf-8")


def verify_password(plain_password: str, password_hash: str) -> bool:
    try:
        return bcrypt.checkpw(plain_password.encode("utf-8"), password_hash.encode("utf-8"))
    except ValueError:
        # Malformed hash or a password bcrypt cannot handle: treat as a failed login.
        return False


# Used when the email does not exist, so a wrong email takes as long as a wrong
# password and response time does not reveal which emails are registered.
_DUMMY_HASH = hash_password("dummy-password-for-timing")


def verify_password_or_dummy(plain_password: str, password_hash: str | None) -> bool:
    if password_hash is None:
        verify_password(plain_password, _DUMMY_HASH)
        return False
    return verify_password(plain_password, password_hash)


@dataclass(frozen=True)
class TokenPayload:
    user_id: int
    role: str


def create_access_token(user_id: int, role: str, now: datetime | None = None) -> str:
    settings = get_settings()
    issued_at = now or datetime.now(timezone.utc)
    payload = {
        "sub": str(user_id),  # JWT requires "sub" to be a string
        "role": role,
        "iat": issued_at,
        "exp": issued_at + timedelta(minutes=settings.jwt_expire_minutes),
    }
    return jwt.encode(payload, settings.jwt_secret, algorithm=settings.jwt_algorithm)


def decode_access_token(token: str) -> TokenPayload:
    settings = get_settings()
    try:
        payload = jwt.decode(
            token,
            settings.jwt_secret,
            algorithms=[settings.jwt_algorithm],
            options={"require": ["sub", "exp"]},
        )
        return TokenPayload(user_id=int(payload["sub"]), role=str(payload.get("role", "user")))
    except jwt.ExpiredSignatureError as exc:
        raise ApiError(401, "TOKEN_EXPIRED", "Access token has expired.", _bearer_header()) from exc
    except (jwt.InvalidTokenError, ValueError, TypeError) as exc:
        raise ApiError(401, "TOKEN_INVALID", "Access token is invalid.", _bearer_header()) from exc


def access_token_lifetime_seconds() -> int:
    return get_settings().jwt_expire_minutes * 60


def _bearer_header() -> dict:
    return {"WWW-Authenticate": "Bearer"}
