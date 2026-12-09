"""Shared FastAPI dependencies for protected endpoints (#4).

Usage in an endpoint:
    current_user: User = Depends(get_current_user)   # any signed-in user
    admin: User = Depends(require_admin)             # admin role only (403 otherwise)
"""

from fastapi import Depends
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.core.security import decode_access_token
from app.db.session import get_db
from app.models.user import User

# auto_error=False: we raise our own contract-shaped 401 instead of FastAPI's default.
_bearer_scheme = HTTPBearer(auto_error=False)


def get_current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
    db: Session = Depends(get_db),
) -> User:
    if credentials is None or not credentials.credentials:
        raise ApiError(401, "TOKEN_MISSING", "Authorization header with a Bearer token is required.",
                       {"WWW-Authenticate": "Bearer"})

    payload = decode_access_token(credentials.credentials)

    user = db.get(User, payload.user_id)
    if user is None:
        # Token is signed correctly but the user no longer exists.
        raise ApiError(401, "TOKEN_INVALID", "Access token is invalid.", {"WWW-Authenticate": "Bearer"})
    return user


def require_admin(current_user: User = Depends(get_current_user)) -> User:
    if current_user.role != "admin":
        raise ApiError(403, "FORBIDDEN", "Admin role is required for this endpoint.")
    return current_user
