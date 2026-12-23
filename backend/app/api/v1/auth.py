import secrets
from datetime import timedelta

from fastapi import APIRouter, File, Form, UploadFile
from sqlalchemy import func, or_, select

from app.services.audit import audit
from app.core.config import settings
from app.core.errors import ApiError
from app.services.face import verify_face
from app.models import AuthSession, Employee, FaceChallenge
from app.schemas import ChangePasswordIn, LoginIn, RefreshIn
from app.core.security import DB, CurrentUser, check_login, hash_password, hash_refresh_token, issue_tokens, make_token, \
    read_token, start_session, verify_password
from app.schemas.serializers import employee_me
from app.services.scope import led_team_ids
from app.models import Team
from app.services.storage import read_image
from app.core.timeutil import as_utc, iso, now_utc

router = APIRouter(prefix="/auth", tags=["auth"])

BAD_LOGIN = ApiError(401, "INVALID_CREDENTIALS", "Wrong login ID or password.")


def _find(db, login: str) -> Employee | None:
    return db.scalar(select(Employee).where(or_(func.lower(Employee.code) == login.lower(),
                                                func.lower(Employee.email) == login.lower())))


@router.post("/login", summary="Step 1 for the mobile apps: password")
def login(body: LoginIn, db: DB):
    """Checks the password and returns a short-lived token for the face check.
    No session exists until the face check passes."""
    emp = _find(db, body.login)
    if not check_login(emp, body.password) or emp.status != "active":
        raise BAD_LOGIN
    if emp.role == "admin":
        raise ApiError(403, "USE_ADMIN_LOGIN", "Admins sign in on the admin dashboard.")
    lifetime = timedelta(minutes=settings.login_challenge_minutes)
    challenge = FaceChallenge(id=secrets.token_hex(16), employee_id=emp.id, purpose="login",
                              expires_at=now_utc() + lifetime)
    db.add(challenge)
    db.commit()
    token = make_token({"typ": "login", "sub": str(emp.id), "cid": challenge.id}, lifetime)
    return {"login_token": token, "challenge_id": challenge.id, "challenge_token": token,
            "expires_at": iso(challenge.expires_at), "role": emp.role,
            "face_check_required": settings.face_check_enabled}


@router.post("/face", summary="Step 2 for the mobile apps: selfie (none when the face check is off)")
@router.post("/face/verify", include_in_schema=False)
def face(db: DB, login_token: str | None = Form(None), challenge_token: str | None = Form(None),
         selfie: UploadFile | None = File(None), capture: UploadFile | None = File(None)):
    token = login_token or challenge_token
    image = selfie or capture
    if not token or (image is None and settings.face_check_enabled):
        raise ApiError(422, "VALIDATION_ERROR", "Send login_token and a selfie.")
    claims = read_token(token, "login")
    challenge = db.get(FaceChallenge, claims.get("cid"))
    if challenge is None or str(challenge.employee_id) != claims.get("sub") or challenge.purpose != "login":
        raise ApiError(401, "CHALLENGE_INVALID", "Please enter your password again.")
    if challenge.used_at is not None:
        raise ApiError(401, "CHALLENGE_USED", "Please enter your password again.")
    if as_utc(challenge.expires_at) < now_utc():
        raise ApiError(401, "CHALLENGE_EXPIRED", "Please enter your password again.")
    emp = db.get(Employee, challenge.employee_id)
    if settings.face_check_enabled:
        data, ext = read_image(image)
        result = verify_face(db, emp, data, ext, "login")
        if not result.matched:
            db.commit()
            return {"matched": False, "retryable": True}
    challenge.used_at = now_utc()
    tokens = start_session(db, emp)
    audit(db, emp, "auth.login", "employee", emp.id)
    db.commit()
    return {"matched": True, **tokens, "refresh_expires_at": iso(tokens["refresh_expires_at"]),
            "profile": employee_me(emp)}


@router.post("/admin/login", summary="Admin dashboard sign-in (password only)")
def admin_login(body: LoginIn, db: DB):
    emp = _find(db, body.login)
    if not check_login(emp, body.password) or emp.status != "active":
        raise BAD_LOGIN
    if emp.role != "admin":
        raise ApiError(403, "FORBIDDEN", "This sign-in is for admins.")
    tokens = start_session(db, emp)
    audit(db, emp, "auth.login", "employee", emp.id)
    db.commit()
    return {**tokens, "refresh_expires_at": iso(tokens["refresh_expires_at"]), "profile": employee_me(emp)}


@router.post("/refresh")
def refresh(body: RefreshIn, db: DB):
    session = db.scalar(select(AuthSession).where(AuthSession.refresh_token_hash == hash_refresh_token(body.refresh_token)))
    if session is None or session.revoked_at is not None or as_utc(session.expires_at) < now_utc():
        raise ApiError(401, "SESSION_REVOKED", "Please log in again.")
    emp = db.get(Employee, session.employee_id)
    if emp is None or emp.status != "active":
        raise ApiError(401, "ACCOUNT_INACTIVE", "Your account is not active.")
    new_refresh = secrets.token_urlsafe(32)
    session.refresh_token_hash = hash_refresh_token(new_refresh)  # rotate
    db.commit()
    tokens = issue_tokens(emp, session, new_refresh)
    return {**tokens, "refresh_expires_at": iso(tokens["refresh_expires_at"])}


@router.post("/logout")
def logout(user: CurrentUser, db: DB):
    session = db.get(AuthSession, user.__dict__.get("_session_id"))
    if session and session.revoked_at is None:
        session.revoked_at = now_utc()
        db.commit()
    return {"ok": True}


@router.get("/me", summary="Profile with role and teams (Team Lead app and admin)")
def me(user: CurrentUser, db: DB):
    out = employee_me(user)
    teams = [db.get(Team, tid) for tid in led_team_ids(db, user)] if user.role == "team_lead" else []
    out["team_ids"] = [t.id for t in teams]
    out["teams"] = [{"id": t.id, "name": t.name,
                     "headcount": sum(1 for m in t.members if m.status == "active" and m.id != user.id)} for t in teams]
    out["team_lead_code"] = user.code if user.role == "team_lead" else None
    out["role_code"] = user.role  # "role" is the display label; apps route on this
    out["display_name"] = user.name
    out["timezone"] = settings.timezone
    return out


@router.post("/change-password")
def change_password(body: ChangePasswordIn, user: CurrentUser, db: DB):
    if not verify_password(body.current_password, user.password_hash):
        raise ApiError(422, "WRONG_PASSWORD", "Your current password is wrong.")
    user.password_hash = hash_password(body.new_password)
    # Sign out every other session.
    for s in db.scalars(select(AuthSession).where(AuthSession.employee_id == user.id, AuthSession.revoked_at.is_(None),
                                                  AuthSession.id != user.__dict__.get("_session_id"))):
        s.revoked_at = now_utc()
    audit(db, user, "auth.change_password", "employee", user.id)
    db.commit()
    return {"ok": True}
