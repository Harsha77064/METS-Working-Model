import hashlib
import secrets
from datetime import timedelta
from typing import Annotated, Any

import bcrypt
import jwt
from fastapi import Depends
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.db import get_db
from app.core.errors import ApiError
from app.models import AuthSession, Employee
from app.core.timeutil import now_utc

ALGORITHM = "HS256"


# ---------------------------------------------------------------- passwords


def hash_password(password: str) -> str:
    return bcrypt.hashpw(password.encode(), bcrypt.gensalt()).decode()


def verify_password(password: str, password_hash: str | None) -> bool:
    raw = password.encode()
    if not password_hash or len(raw) > 72:
        return False
    return bcrypt.checkpw(raw, password_hash.encode())


# Used to spend the same time on unknown logins as on wrong passwords.
_DUMMY_HASH = hash_password("not-a-real-password")


def check_login(employee: Employee | None, password: str) -> bool:
    if employee is None:
        verify_password(password, _DUMMY_HASH)
        return False
    return verify_password(password, employee.password_hash)


# ---------------------------------------------------------------- tokens


def make_token(claims: dict[str, Any], lifetime: timedelta) -> str:
    now = now_utc()
    return jwt.encode({**claims, "iat": now, "exp": now + lifetime}, settings.secret_key, algorithm=ALGORITHM)


def read_token(token: str, token_type: str) -> dict[str, Any]:
    try:
        claims = jwt.decode(token, settings.secret_key, algorithms=[ALGORITHM])
    except jwt.ExpiredSignatureError:
        raise ApiError(401, "TOKEN_EXPIRED", "Your session has expired. Please log in again.")
    except jwt.InvalidTokenError:
        raise ApiError(401, "TOKEN_INVALID", "Please log in again.")
    if claims.get("typ") != token_type:
        raise ApiError(401, "TOKEN_INVALID", "Please log in again.")
    return claims


def hash_refresh_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def start_session(db: Session, employee: Employee) -> dict[str, Any]:
    """Create a session and return access and refresh tokens. Caller commits."""
    refresh = secrets.token_urlsafe(32)
    session = AuthSession(
        employee_id=employee.id,
        refresh_token_hash=hash_refresh_token(refresh),
        expires_at=now_utc() + timedelta(days=settings.refresh_token_days),
    )
    db.add(session)
    db.flush()
    return issue_tokens(employee, session, refresh)


def issue_tokens(employee: Employee, session: AuthSession, refresh: str) -> dict[str, Any]:
    lifetime = timedelta(minutes=settings.access_token_minutes)
    access = make_token({"typ": "access", "sub": str(employee.id), "sid": session.id, "role": employee.role}, lifetime)
    return {
        "access_token": access,
        "token_type": "bearer",
        "expires_in": int(lifetime.total_seconds()),
        "refresh_token": refresh,
        "refresh_expires_at": session.expires_at,
    }


# ---------------------------------------------------------------- request user

_bearer = HTTPBearer(auto_error=False)


def current_user(
    creds: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
    db: Annotated[Session, Depends(get_db)],
) -> Employee:
    if creds is None:
        raise ApiError(401, "UNAUTHORIZED", "Please log in.")
    claims = read_token(creds.credentials, "access")
    session = db.get(AuthSession, claims.get("sid"))
    if session is None or session.revoked_at is not None or str(session.employee_id) != claims.get("sub"):
        raise ApiError(401, "SESSION_REVOKED", "Please log in again.")
    employee = db.get(Employee, session.employee_id)
    if employee is None or employee.status != "active":
        raise ApiError(401, "ACCOUNT_INACTIVE", "Your account is not active.")
    # Remember the session so logout can revoke it.
    employee.__dict__["_session_id"] = session.id
    return employee


CurrentUser = Annotated[Employee, Depends(current_user)]
DB = Annotated[Session, Depends(get_db)]


def require_roles(*roles: str):
    def check(user: CurrentUser) -> Employee:
        if user.role not in roles:
            raise ApiError(403, "FORBIDDEN", "Your role cannot use this.")
        return user

    return check


AdminUser = Annotated[Employee, Depends(require_roles("admin"))]
LeadUser = Annotated[Employee, Depends(require_roles("team_lead", "admin"))]
FieldUser = Annotated[Employee, Depends(require_roles("executive", "team_lead"))]
