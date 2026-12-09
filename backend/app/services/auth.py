"""AuthService from the class diagram (3.3): login(email, password) and getMe()."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.core.security import (
    access_token_lifetime_seconds,
    create_access_token,
    verify_password_or_dummy,
)
from app.models.user import User
from app.schemas.auth import LoginResponse, UserResponse


class AuthService:
    def login(self, db: Session, email: str, password: str) -> LoginResponse:
        user = db.scalar(select(User).where(User.email == email))

        password_ok = verify_password_or_dummy(password, user.password_hash if user else None)
        if user is None or not password_ok:
            # Same error for unknown email and wrong password (no account enumeration).
            raise ApiError(401, "INVALID_CREDENTIALS", "Email or password is incorrect.")

        return LoginResponse(
            access_token=create_access_token(user.id, user.role),
            expires_in=access_token_lifetime_seconds(),
            user=UserResponse.model_validate(user),
        )

    def getMe(self, user: User) -> UserResponse:
        return UserResponse.model_validate(user)
