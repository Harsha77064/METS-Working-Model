"""Routes for field staff (Market Executives and Team Leads doing their own work).

Paths follow the Executive app's BACKEND_HANDOVER.md, with the Team Lead
handoff's names added as aliases where they differ.
"""

import json
from datetime import date
from typing import Literal

from fastapi import APIRouter, File, Form, Query, Request, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel, ValidationError
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError

from app.core.config import settings
from app.core.errors import ApiError, not_found
from app.models import AttendanceException, Employee, FaceCapture, LeaveRequest, LocationPoint, Notification, PayrollLine, \
    Visit, VisitPhoto
from app.schemas import CheckInData, CheckOutData, ExceptionIn, LeaveIn, TrackingIn, VisitIn
from app.core.security import DB, CurrentUser, FieldUser
from app.schemas.serializers import attendance_day, employee_me, payslip, shift as shift_json, visit as visit_json
from app.services import attendance as att
from app.services.scope import led_team_ids
from app.services.targets import executive_report
from app.services.visits import get_visit, save_visit
from app.services.storage import absolute_path, check_signature, read_image
from app.core.timeutil import as_utc, iso, local_day_bounds, now_utc, parse_month, today_local

router = APIRouter(tags=["field app"])


def parse_data[T: BaseModel](raw: str | None, model: type[T]) -> T:
    """Read the JSON text the apps send in the multipart field called `data`."""
    try:
        return model.model_validate(json.loads(raw or "{}"))
    except json.JSONDecodeError:
        raise ApiError(422, "VALIDATION_ERROR", "The data field must be JSON.")
    except ValidationError as e:
        err = e.errors()[0]
        field = ".".join(str(p) for p in err["loc"])
        raise ApiError(422, "VALIDATION_ERROR", f"{field}: {err['msg']}" if field else err["msg"])


# ---------------------------------------------------------------- profile


@router.get("/me")
def me(user: CurrentUser):
    return employee_me(user)


@router.get("/me/summary")
def summary(user: FieldUser, db: DB):
    today = today_local()
    lo, hi = local_day_bounds(today, today)
    done = db.scalar(select(func.count()).select_from(Visit).where(
        Visit.employee_id == user.id, Visit.status != "draft", Visit.created_at >= lo, Visit.created_at < hi)) or 0
    period = f"{today.year}-{today.month:02d}"
    report = executive_report(db, user, period)
    return {
        "visits_done_today": done,
        "visits_planned_today": user.team.daily_visit_target if user.team else 6,
        "sales": report["sales"],
    }


# ---------------------------------------------------------------- attendance


@router.get("/attendance/today")
def attendance_today(user: FieldUser, db: DB):
    today = today_local()
    days = att.day_statuses(db, user, today, today)
    return attendance_day(days[0]) if days and days[0].shift else None


@router.get("/attendance/active", summary="Open shift, if any (Team Lead app)")
def attendance_active(user: FieldUser, db: DB):
    s = att.open_shift(db, user.id)
    return {"shift": shift_json(s) if s else None, "tracking_session_id": s.id if s else None}


@router.get("/attendance")
def attendance_month(user: FieldUser, db: DB, month: str | None = None):
    period, start, end = parse_month(month)
    days = att.day_statuses(db, user, start, end)
    return {"month": start.isoformat(), "totals": att.totals(days), "days": [attendance_day(d) for d in days]}


@router.get("/attendance/my-history", summary="Own shifts (Team Lead app)")
def my_history(user: FieldUser, db: DB, from_: str | None = Query(None, alias="from"), to: str | None = None):
    start = date.fromisoformat(from_) if from_ else (user.joined_on or date(2000, 1, 1))
    end = date.fromisoformat(to) if to else today_local()
    days = att.day_statuses(db, user, start, end)
    completed = [d.shift for d in days if d.shift and d.shift.check_out_at]
    return {
        "items": [attendance_day(d) for d in days],
        "next_cursor": None,
        "summary": {"completed_shifts": len(completed), "worked_seconds": sum(s.worked_seconds or 0 for s in completed)},
    }


@router.post("/attendance/check-in")
@router.post("/attendance/check-in/face", include_in_schema=False)
def check_in(user: FieldUser, db: DB, data: str = Form(...), selfie: UploadFile | None = File(None),
             capture: UploadFile | None = File(None)):
    body = parse_data(data, CheckInData)
    image = selfie or capture
    if not settings.face_check_enabled:
        image = None
    elif image is None:
        raise ApiError(422, "VALIDATION_ERROR", "A selfie is required to check in.")
    att.check_in(db, user, body.geo, read_image(image) if image else None)
    today = today_local()
    return attendance_day(att.day_statuses(db, user, today, today)[0])


@router.post("/attendance/check-out")
@router.post("/attendance/check-out/face", include_in_schema=False)
async def check_out(request: Request, user: FieldUser, db: DB):
    """Accepts `{}` as JSON (Executive app) or multipart with `data` and a selfie (Team Lead app)."""
    selfie = None
    if request.headers.get("content-type", "").startswith("multipart/"):
        form = await request.form()
        body = parse_data(form.get("data"), CheckOutData)
        image = form.get("selfie") or form.get("capture")
        if settings.face_check_enabled and image is not None and hasattr(image, "file"):
            selfie = read_image(image)
    else:
        raw = await request.body()
        body = parse_data(raw.decode() if raw else "{}", CheckOutData)
    s = att.check_out(db, user, body.geo, selfie, body.shift_id)
    day = next(d for d in att.day_statuses(db, user, s.work_date, s.work_date) if d.shift)
    return attendance_day(day) | {"shift": shift_json(s)}


@router.post("/leave", summary="Request leave")
def request_leave(body: LeaveIn, user: FieldUser, db: DB):
    if body.end_date < body.start_date:
        raise ApiError(422, "VALIDATION_ERROR", "The end date is before the start date.")
    lv = LeaveRequest(employee_id=user.id, start_date=body.start_date, end_date=body.end_date,
                      leave_type=body.leave_type, reason=body.reason)
    db.add(lv)
    db.commit()
    return {"id": lv.id, "status": lv.status}


@router.get("/leave")
def my_leave(user: FieldUser, db: DB):
    rows = db.scalars(select(LeaveRequest).where(LeaveRequest.employee_id == user.id).order_by(LeaveRequest.start_date.desc()))
    return [{"id": r.id, "start_date": r.start_date.isoformat(), "end_date": r.end_date.isoformat(),
             "leave_type": r.leave_type, "reason": r.reason, "status": r.status, "review_note": r.review_note} for r in rows]


@router.post("/attendance/exception-requests", summary="Ask Admin to fix attendance or excuse a failed face check")
def exception_request(body: ExceptionIn, user: FieldUser, db: DB):
    ex = AttendanceException(employee_id=user.id, kind=body.kind, work_date=body.work_date, detail=body.detail)
    db.add(ex)
    db.commit()
    return {"id": ex.id, "status": ex.status}


# ---------------------------------------------------------------- live location


@router.post("/tracking/location")
def tracking_location(body: TrackingIn, user: FieldUser, db: DB):
    s = att.open_shift(db, user.id)
    if s is None:
        raise ApiError(409, "NO_ACTIVE_SHIFT", "Location is only recorded while you are checked in.")
    accepted, duplicate, rejected = [], [], []
    now = now_utc()
    for p in body.points:
        taken = as_utc(p.captured_at)
        if taken < as_utc(s.check_in_at) or taken > now:
            rejected.append({"client_event_id": p.client_event_id, "reason": "outside_shift"})
            continue
        try:
            with db.begin_nested():
                db.add(LocationPoint(employee_id=user.id, shift_id=s.id, client_event_id=p.client_event_id,
                                     latitude=p.latitude, longitude=p.longitude, accuracy_m=p.accuracy_m,
                                     captured_at=taken))
            accepted.append(p.client_event_id)
        except IntegrityError:
            duplicate.append(p.client_event_id)
    db.commit()
    return {"accepted": accepted, "duplicate": duplicate, "rejected": rejected}


# ---------------------------------------------------------------- visits


@router.get("/visits", summary="Own visits (scope=mine) or a lead's team visits (scope=team)")
def list_visits(request: Request, user: CurrentUser, db: DB, scope: Literal["mine", "team"] = "mine",
                status: str | None = None, employee_id: int | None = None, team_id: int | None = None,
                limit: int = Query(200, ge=1, le=500)):
    q = select(Visit)
    if scope == "mine":
        q = q.where(Visit.employee_id == user.id)
    else:
        teams = led_team_ids(db, user)
        if team_id is not None:
            if team_id not in teams:
                raise not_found("Team")
            teams = [team_id]
        q = q.join(Visit.employee).where(Employee.team_id.in_(teams), Visit.employee_id != user.id,
                                         Visit.status != "draft")
        if employee_id is not None:
            q = q.where(Visit.employee_id == employee_id)
    if status:
        q = q.where(Visit.status.in_(status.split(",")))
    rows = db.scalars(q.order_by(Visit.created_at.desc(), Visit.id.desc()).limit(limit))
    return [visit_json(db, request, v, user) for v in rows]


@router.get("/visits/{ref}")
def get_one_visit(ref: str, request: Request, user: CurrentUser, db: DB):
    v = get_visit(db, user, ref)
    if v.status == "draft" and v.employee_id != user.id:
        raise not_found("Visit")
    return visit_json(db, request, v, user)


@router.post("/visits")
def create_visit(request: Request, user: FieldUser, db: DB, data: str = Form(...),
                 photos: list[UploadFile] = File(default_factory=list)):
    body = parse_data(data, VisitIn)
    return visit_json(db, request, save_visit(db, user, body, photos), user)


@router.put("/visits/{ref}")
def update_visit(ref: str, request: Request, user: FieldUser, db: DB, data: str = Form(...),
                 photos: list[UploadFile] = File(default_factory=list)):
    body = parse_data(data, VisitIn)
    v = get_visit(db, user, ref)
    return visit_json(db, request, save_visit(db, user, body, photos, v), user)


# ---------------------------------------------------------------- targets and pay


@router.get("/targets")
def targets(user: FieldUser, db: DB, month: str | None = None):
    period, _, _ = parse_month(month)
    return executive_report(db, user, period)


@router.get("/payslips")
def payslips(user: FieldUser, db: DB):
    rows = db.scalars(select(PayrollLine).where(PayrollLine.employee_id == user.id, PayrollLine.status == "paid")
                      .order_by(PayrollLine.period.desc()))
    return [payslip(r) for r in rows]


# ---------------------------------------------------------------- notifications


@router.get("/notifications")
def notifications(user: CurrentUser, db: DB, unread_only: bool = False, limit: int = Query(50, ge=1, le=200)):
    q = select(Notification).where(Notification.recipient_id == user.id)
    if unread_only:
        q = q.where(Notification.read_at.is_(None))
    rows = db.scalars(q.order_by(Notification.id.desc()).limit(limit))
    unread = db.scalar(select(func.count()).select_from(Notification).where(
        Notification.recipient_id == user.id, Notification.read_at.is_(None)))
    return {"items": [{"id": n.id, "title": n.title, "body": n.body, "record_type": n.record_type,
                       "record_id": n.record_id, "read": n.read_at is not None, "created_at": iso(n.created_at)}
                      for n in rows], "unread": unread, "next_cursor": None}


@router.patch("/notifications/{notification_id}")
def mark_read(notification_id: int, user: CurrentUser, db: DB):
    n = db.get(Notification, notification_id)
    if n is None or n.recipient_id != user.id:
        raise not_found("Notification")
    n.read_at = n.read_at or now_utc()
    db.commit()
    return {"id": n.id, "read": True}


# ---------------------------------------------------------------- files


@router.get("/files/{kind}/{obj_id}", name="get_file", include_in_schema=False)
def get_file(kind: str, obj_id: int, exp: int, sig: str, db: DB):
    """Photos are served by signed links, so <img> and Image.network work without a token."""
    check_signature(kind, obj_id, exp, sig)
    model = {"visit-photo": VisitPhoto, "capture": FaceCapture}.get(kind)
    row = db.get(model, obj_id) if model else None
    if row is None:
        raise not_found("File")
    path = absolute_path(row.path)
    if not path.exists():
        raise not_found("File")
    return FileResponse(path, headers={"Cache-Control": "private, max-age=600"})
