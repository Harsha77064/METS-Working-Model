"""Admin dashboard routes. Every route here needs the admin role."""

from datetime import date, timedelta

from fastapi import APIRouter, Depends, File, Query, Request, UploadFile
from pydantic import BaseModel
from sqlalchemy import func, or_, select
from sqlalchemy.exc import IntegrityError

from app.services.audit import audit, notify
from app.core.errors import ApiError, not_found
from app.models import AttendanceException, AuditLog, AuthSession, DeductionPolicy, Employee, Holiday, IncentiveRule, LeaveRequest, \
    PayrollLine, PayrollRecommendation, SalaryComponent, SalaryStructure, TargetAssignment, Team, Visit
from app.schemas import BroadcastIn, DecisionIn, DeductionPolicyIn, EmployeeCreate, EmployeeUpdate, HolidayIn, IncentiveRuleIn, \
    PasswordResetIn, PayrollAdjustIn, PayrollHoldIn, PayrollPayIn, SalaryComponentIn, SalaryStructureIn, TargetIn, \
    TargetUpdate, TeamCreate, TeamUpdate
from app.core.config import settings
from app.core.security import DB, AdminUser, hash_password, require_roles
from app.schemas.serializers import attendance_day, employee_admin, employee_brief, payroll_line, visit as visit_json
from app.services import attendance as att
from app.services import payroll as pay
from app.services.scope import team_members
from app.services.targets import METRICS, progress
from app.services.storage import read_image, save_image
from app.core.timeutil import iso, local_date, local_day_bounds, now_utc, parse_month, today_local
from app.api.v1.team_lead import _day_status, _latest_point

router = APIRouter(prefix="/admin", tags=["admin"], dependencies=[Depends(require_roles("admin"))])


def _get(db, model, obj_id: int, what: str):
    row = db.get(model, obj_id)
    if row is None:
        raise not_found(what)
    return row


def _commit(db, conflict_message: str) -> None:
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise ApiError(409, "CONFLICT", conflict_message)


# ---------------------------------------------------------------- dashboard


@router.get("/dashboard")
def dashboard(db: DB, days: int = Query(14, ge=1, le=90)):
    today = today_local()
    staff = list(db.scalars(select(Employee).where(Employee.status == "active", Employee.role != "admin")))
    statuses = [att.day_statuses(db, e, today, today) for e in staff]
    checked_in = sum(1 for d in statuses if d and d[0].status in ("present", "late"))
    late = sum(1 for d in statuses if d and d[0].status == "late")
    on_leave = sum(1 for d in statuses if d and d[0].status == "leave")
    by_status = dict(db.execute(select(Visit.status, func.count()).group_by(Visit.status)).all())
    start = today - timedelta(days=days - 1)
    lo, hi = local_day_bounds(start, today)
    trend: dict[str, dict[str, int]] = {}
    for created, status in db.execute(select(Visit.created_at, Visit.status).where(
            Visit.status != "draft", Visit.created_at >= lo, Visit.created_at < hi)):
        key = local_date(created).isoformat()
        row = trend.setdefault(key, {"visits": 0, "approved": 0})
        row["visits"] += 1
        row["approved"] += status == "approved"
    period = f"{today.year}-{today.month:02d}"
    teams = []
    for t in db.scalars(select(Team).where(Team.status == "active").order_by(Team.name)):
        people = team_members(db, t)
        present = sum(1 for p in people if (d := att.day_statuses(db, p, today, today)) and d[0].status in ("present", "late"))
        rows = [progress(db, a) for p in people for a in db.scalars(select(TargetAssignment).where(
            TargetAssignment.employee_id == p.id, TargetAssignment.period == period))]
        target = sum(r["target"] for r in rows if r["metric"] == "eligible_visits")
        achieved = sum(r["achieved"] for r in rows if r["metric"] == "eligible_visits")
        teams.append({"id": t.id, "name": t.name, "lead": t.lead.name if t.lead else None,
                      "present": present, "headcount": len(people), "visits_approved": achieved,
                      "achievement_pct": round(achieved / target * 100, 1) if target else 0.0})
    return {
        "date": today.isoformat(),
        "headcount": len(staff),
        "attendance": {"checked_in": checked_in, "late": late, "on_leave": on_leave},
        "visits": {k: by_status.get(k, 0) for k in ("pending", "escalated", "correction", "approved", "rejected")},
        "pending_reviews": {
            "leave": db.scalar(select(func.count()).select_from(LeaveRequest).where(LeaveRequest.status == "pending")),
            "attendance_exceptions": db.scalar(select(func.count()).select_from(AttendanceException).where(
                AttendanceException.status == "pending")),
            "escalated_visits": by_status.get("escalated", 0),
        },
        "visit_trend": [{"day": k, **v} for k, v in sorted(trend.items())],
        "teams": teams,
    }


# ---------------------------------------------------------------- employees


@router.get("/employees")
def list_employees(db: DB, q: str | None = None, team_id: int | None = None, role: str | None = None,
                   status: str | None = None):
    query = select(Employee)
    if q:
        like = f"%{q.lower()}%"
        query = query.where(or_(func.lower(Employee.name).like(like), func.lower(Employee.code).like(like),
                                func.lower(func.coalesce(Employee.email, "")).like(like)))
    if team_id:
        query = query.where(Employee.team_id == team_id)
    if role:
        query = query.where(Employee.role == role)
    if status:
        query = query.where(Employee.status == status)
    return [employee_admin(e) for e in db.scalars(query.order_by(Employee.name))]


def _check_refs(db, team_id: int | None, structure_id: int | None) -> None:
    if team_id is not None:
        _get(db, Team, team_id, "Team")
    if structure_id is not None:
        _get(db, SalaryStructure, structure_id, "Salary structure")


def _lead_empty_team(db, emp: Employee) -> None:
    """A Team Lead put into a team that has no lead becomes its lead."""
    if emp.role == "team_lead" and emp.status == "active" and emp.team_id:
        team = db.get(Team, emp.team_id)
        if team.lead_id is None:
            team.lead_id = emp.id


@router.post("/employees", status_code=201)
def create_employee(body: EmployeeCreate, user: AdminUser, db: DB):
    _check_refs(db, body.team_id, body.salary_structure_id)
    data = body.model_dump(exclude={"password"})
    # Days before joining are not counted as absent, so there must be a date.
    data["joined_on"] = data["joined_on"] or today_local()
    emp = Employee(**data, password_hash=hash_password(body.password))
    db.add(emp)
    _commit(db, "An employee with this code or email already exists.")
    _lead_empty_team(db, emp)
    audit(db, user, "employee.create", "employee", emp.id, code=emp.code)
    db.commit()
    return employee_admin(emp)


@router.get("/employees/{employee_id}")
def get_employee(employee_id: int, db: DB):
    return employee_admin(_get(db, Employee, employee_id, "Employee"))


@router.patch("/employees/{employee_id}")
def update_employee(employee_id: int, body: EmployeeUpdate, user: AdminUser, db: DB):
    emp = _get(db, Employee, employee_id, "Employee")
    changes = body.model_dump(exclude_unset=True)
    _check_refs(db, changes.get("team_id"), changes.get("salary_structure_id"))
    for k, v in changes.items():
        setattr(emp, k, v)
    _commit(db, "An employee with this email already exists.")
    if "team_id" in changes or "role" in changes:
        _lead_empty_team(db, emp)
    audit(db, user, "employee.update", "employee", emp.id, fields=sorted(changes))
    db.commit()
    return employee_admin(emp)


@router.post("/employees/{employee_id}/reset-password")
def reset_password(employee_id: int, body: PasswordResetIn, user: AdminUser, db: DB):
    emp = _get(db, Employee, employee_id, "Employee")
    emp.password_hash = hash_password(body.new_password)
    for s in db.scalars(select(AuthSession).where(AuthSession.employee_id == emp.id, AuthSession.revoked_at.is_(None))):
        s.revoked_at = now_utc()
    audit(db, user, "employee.reset_password", "employee", emp.id)
    db.commit()
    return {"ok": True}


@router.post("/employees/{employee_id}/face-enrollment")
def enroll_face(employee_id: int, user: AdminUser, db: DB, photo: UploadFile = File(...)):
    """Store the reference photo a real face provider will compare selfies against."""
    emp = _get(db, Employee, employee_id, "Employee")
    raw, ext = read_image(photo)
    emp.face_reference_path = save_image(raw, ext, f"face-reference/{emp.id}")
    audit(db, user, "employee.face_enroll", "employee", emp.id)
    db.commit()
    return employee_admin(emp)


# ---------------------------------------------------------------- teams


def _team_json(db, t: Team) -> dict:
    return {"id": t.id, "name": t.name, "lead": employee_brief(t.lead), "members": len(team_members(db, t)),
            "territories": t.territories, "shift_start": t.shift_start, "shift_end": t.shift_end,
            "work_days": t.work_days, "daily_visit_target": t.daily_visit_target, "status": t.status}


def _check_lead(db, lead_id: int | None) -> None:
    if lead_id is not None:
        lead = _get(db, Employee, lead_id, "Team lead")
        if lead.role != "team_lead":
            raise ApiError(422, "VALIDATION_ERROR", "The team lead must have the team_lead role.")


@router.get("/teams")
def list_teams(db: DB):
    return [_team_json(db, t) for t in db.scalars(select(Team).order_by(Team.name))]


@router.post("/teams", status_code=201)
def create_team(body: TeamCreate, user: AdminUser, db: DB):
    _check_lead(db, body.lead_id)
    team = Team(**body.model_dump())
    db.add(team)
    _commit(db, "A team with this name already exists.")
    if team.lead_id:
        db.get(Employee, team.lead_id).team_id = team.id
    audit(db, user, "team.create", "team", team.id, name=team.name)
    db.commit()
    return _team_json(db, team)


@router.patch("/teams/{team_id}")
def update_team(team_id: int, body: TeamUpdate, user: AdminUser, db: DB):
    team = _get(db, Team, team_id, "Team")
    changes = body.model_dump(exclude_unset=True)
    _check_lead(db, changes.get("lead_id"))
    for k, v in changes.items():
        setattr(team, k, v)
    if changes.get("lead_id"):
        db.get(Employee, team.lead_id).team_id = team.id
    _commit(db, "A team with this name already exists.")
    audit(db, user, "team.update", "team", team.id, fields=sorted(changes))
    db.commit()
    return _team_json(db, team)


# ---------------------------------------------------------------- attendance and leave


@router.get("/attendance/summary")
def attendance_summary(db: DB, month: str | None = None, team_id: int | None = None):
    period, start, end = parse_month(month)
    q = select(Employee).where(Employee.status == "active", Employee.role != "admin")
    if team_id:
        q = q.where(Employee.team_id == team_id)
    items = []
    for e in db.scalars(q.order_by(Employee.name)):
        t = att.totals(att.day_statuses(db, e, start, end))
        working = att.count_work_days(db, e, start, end)
        paid = t["present"] + t["late"] + t["leave"]
        items.append({"employee": employee_brief(e), "team": e.team.name if e.team else None, **t,
                      "working_days": working, "attendance_pct": round(paid / working * 100, 1) if working else 0.0})
    return {"period": period, "items": items}


@router.get("/attendance/employees/{employee_id}")
def employee_attendance(employee_id: int, db: DB, month: str | None = None):
    emp = _get(db, Employee, employee_id, "Employee")
    period, start, end = parse_month(month)
    days = att.day_statuses(db, emp, start, end)
    return {"period": period, "employee": employee_brief(emp), "totals": att.totals(days),
            "days": [attendance_day(d) for d in days]}


def _request_json(r) -> dict:
    out = {"id": r.id, "employee": employee_brief(r.employee), "status": r.status, "review_note": r.review_note,
           "reviewed_at": iso(r.reviewed_at), "created_at": iso(r.created_at)}
    if isinstance(r, LeaveRequest):
        out |= {"start_date": r.start_date.isoformat(), "end_date": r.end_date.isoformat(),
                "days": (r.end_date - r.start_date).days + 1, "leave_type": r.leave_type, "reason": r.reason}
    else:
        out |= {"kind": r.kind, "work_date": r.work_date.isoformat(), "detail": r.detail}
    return out


@router.get("/attendance/exceptions")
def list_exceptions(db: DB, kind: str | None = None, status: str | None = "pending"):
    q = select(AttendanceException)
    if kind:
        q = q.where(AttendanceException.kind == kind)
    if status:
        q = q.where(AttendanceException.status == status)
    return [_request_json(r) for r in db.scalars(q.order_by(AttendanceException.created_at.desc()))]


@router.get("/leave")
def list_leave(db: DB, status: str | None = "pending"):
    q = select(LeaveRequest)
    if status:
        q = q.where(LeaveRequest.status == status)
    return [_request_json(r) for r in db.scalars(q.order_by(LeaveRequest.start_date))]


def _decide(db, user, row, decision: str, note: str | None, entity: str):
    if row.status != "pending":
        raise ApiError(409, "ALREADY_DECIDED", f"This request is already {row.status}.")
    row.status = "approved" if decision == "approve" else "rejected"
    row.reviewed_by_id, row.reviewed_at, row.review_note = user.id, now_utc(), note
    audit(db, user, f"{entity}.{decision}", entity, row.id, note=note)
    notify(db, row.employee_id, f"Your {entity.replace('_', ' ')} request was {row.status}", note, entity, row.id)
    db.commit()
    return _request_json(row)


@router.post("/leave/{request_id}/{decision}")
def decide_leave(request_id: int, decision: str, body: DecisionIn, user: AdminUser, db: DB):
    if decision not in ("approve", "reject"):
        raise not_found("Action")
    return _decide(db, user, _get(db, LeaveRequest, request_id, "Leave request"), decision, body.note, "leave")


@router.post("/attendance/exceptions/{request_id}/{decision}")
def decide_exception(request_id: int, decision: str, body: DecisionIn, user: AdminUser, db: DB):
    if decision not in ("approve", "reject"):
        raise not_found("Action")
    row = _get(db, AttendanceException, request_id, "Attendance request")
    return _decide(db, user, row, decision, body.note, "attendance_exception")


@router.get("/holidays")
def list_holidays(db: DB, year: int | None = None):
    q = select(Holiday)
    if year:
        q = q.where(Holiday.date.between(date(year, 1, 1), date(year, 12, 31)))
    return [{"id": h.id, "name": h.name, "date": h.date.isoformat(), "type": h.type}
            for h in db.scalars(q.order_by(Holiday.date))]


@router.post("/holidays", status_code=201)
def create_holiday(body: HolidayIn, user: AdminUser, db: DB):
    h = Holiday(**body.model_dump())
    db.add(h)
    _commit(db, "There is already a holiday on this date.")
    audit(db, user, "holiday.create", "holiday", h.id, name=h.name)
    db.commit()
    return {"id": h.id, "name": h.name, "date": h.date.isoformat(), "type": h.type}


@router.put("/holidays/{holiday_id}")
def update_holiday(holiday_id: int, body: HolidayIn, user: AdminUser, db: DB):
    h = _get(db, Holiday, holiday_id, "Holiday")
    for k, v in body.model_dump().items():
        setattr(h, k, v)
    _commit(db, "There is already a holiday on this date.")
    audit(db, user, "holiday.update", "holiday", h.id)
    db.commit()
    return {"id": h.id, "name": h.name, "date": h.date.isoformat(), "type": h.type}


@router.delete("/holidays/{holiday_id}", status_code=204)
def delete_holiday(holiday_id: int, user: AdminUser, db: DB):
    db.delete(_get(db, Holiday, holiday_id, "Holiday"))
    audit(db, user, "holiday.delete", "holiday", holiday_id)
    db.commit()


# ---------------------------------------------------------------- live tracking and visits


@router.get("/tracking/live")
def live_all(db: DB):
    today = today_local()
    items = []
    for t in db.scalars(select(Team).where(Team.status == "active")):
        for m in team_members(db, t):
            status, s = _day_status(db, m, today)
            items.append({"employee": employee_brief(m), "team": t.name, "attendance_status": status,
                          "location": _latest_point(db, m, s)})
    return {"items": items}


@router.get("/visits")
def list_visits(request: Request, user: AdminUser, db: DB, status: str | None = None, team_id: int | None = None,
                employee_id: int | None = None, from_: date | None = Query(None, alias="from"), to: date | None = None,
                limit: int = Query(200, ge=1, le=2000)):
    """Statuses: pending, escalated (flagged and sent to Admin), correction, approved, rejected."""
    q = select(Visit).join(Visit.employee).where(Visit.status != "draft")
    if status:
        q = q.where(Visit.status.in_(status.split(",")))
    if team_id:
        q = q.where(Employee.team_id == team_id)
    if employee_id:
        q = q.where(Visit.employee_id == employee_id)
    if from_ or to:
        lo, hi = local_day_bounds(from_ or date(2000, 1, 1), to or today_local())
        q = q.where(Visit.created_at >= lo, Visit.created_at < hi)
    rows = db.scalars(q.order_by(Visit.created_at.desc()).limit(limit))
    return [visit_json(db, request, v, user) for v in rows]


# ---------------------------------------------------------------- targets


@router.get("/metrics")
def metrics():
    return [{"metric": k, **v} for k, v in METRICS.items()]


@router.get("/targets")
def list_targets(db: DB, period: str | None = None, employee_id: int | None = None):
    period = parse_month(period)[0]
    q = select(TargetAssignment).where(TargetAssignment.period == period)
    if employee_id:
        q = q.where(TargetAssignment.employee_id == employee_id)
    return [progress(db, a) | {"employee": employee_brief(a.employee)} for a in db.scalars(q.order_by(TargetAssignment.id))]


@router.post("/targets", status_code=201)
def create_target(body: TargetIn, user: AdminUser, db: DB):
    _get(db, Employee, body.employee_id, "Employee")
    a = TargetAssignment(**body.model_dump())
    db.add(a)
    _commit(db, "This employee already has this target for the month.")
    audit(db, user, "target.create", "target", a.id, metric=a.metric, period=a.period, target=a.target)
    db.commit()
    return progress(db, a) | {"employee": employee_brief(a.employee)}


@router.patch("/targets/{target_id}")
def update_target(target_id: int, body: TargetUpdate, user: AdminUser, db: DB):
    a = _get(db, TargetAssignment, target_id, "Target")
    for k, v in body.model_dump(exclude_unset=True).items():
        setattr(a, k, v)
    audit(db, user, "target.update", "target", a.id)
    db.commit()
    return progress(db, a) | {"employee": employee_brief(a.employee)}


@router.delete("/targets/{target_id}", status_code=204)
def delete_target(target_id: int, user: AdminUser, db: DB):
    db.delete(_get(db, TargetAssignment, target_id, "Target"))
    audit(db, user, "target.delete", "target", target_id)
    db.commit()


# ---------------------------------------------------------------- salary configuration


def _crud(path: str, model, schema: type[BaseModel], what: str, order) -> None:
    def as_json(row) -> dict:
        return {c.name: (v.isoformat() if isinstance(v := getattr(row, c.name), date) else v)
                for c in model.__table__.columns}

    @router.get(f"/{path}", name=f"list_{path}", tags=["admin: salary"])
    def _list(db: DB):
        return [as_json(r) for r in db.scalars(select(model).order_by(order))]

    @router.post(f"/{path}", status_code=201, name=f"create_{path}", tags=["admin: salary"])
    def _create(body: schema, user: AdminUser, db: DB):  # type: ignore[valid-type]
        row = model(**body.model_dump())
        db.add(row)
        _commit(db, f"This {what} already exists.")
        audit(db, user, f"{path}.create", path, row.id)
        db.commit()
        return as_json(row)

    @router.put(f"/{path}/{{obj_id}}", name=f"update_{path}", tags=["admin: salary"])
    def _update(obj_id: int, body: schema, user: AdminUser, db: DB):  # type: ignore[valid-type]
        row = _get(db, model, obj_id, what.capitalize())
        for k, v in body.model_dump().items():
            setattr(row, k, v)
        _commit(db, f"This {what} already exists.")
        audit(db, user, f"{path}.update", path, row.id)
        db.commit()
        return as_json(row)

    @router.delete(f"/{path}/{{obj_id}}", status_code=204, name=f"delete_{path}", tags=["admin: salary"])
    def _delete(obj_id: int, user: AdminUser, db: DB):
        db.delete(_get(db, model, obj_id, what.capitalize()))
        _commit(db, f"This {what} is still in use.")
        audit(db, user, f"{path}.delete", path, obj_id)
        db.commit()


_crud("salary-structures", SalaryStructure, SalaryStructureIn, "salary structure", SalaryStructure.id)
_crud("salary-components", SalaryComponent, SalaryComponentIn, "salary component", SalaryComponent.id)
_crud("incentive-rules", IncentiveRule, IncentiveRuleIn, "incentive rule", IncentiveRule.min_achievement)
_crud("deduction-policies", DeductionPolicy, DeductionPolicyIn, "deduction policy", DeductionPolicy.id)


# ---------------------------------------------------------------- payroll


@router.post("/payroll/{period}/calculate", tags=["admin: payroll"])
def calculate(period: str, user: AdminUser, db: DB):
    result = pay.calculate_period(db, period)
    audit(db, user, "payroll.calculate", "payroll", period, calculated=result["calculated"])
    db.commit()
    return result


@router.get("/payroll/{period}", tags=["admin: payroll"])
def payroll(period: str, db: DB):
    period = parse_month(period)[0]
    lines = db.scalars(select(PayrollLine).where(PayrollLine.period == period).order_by(PayrollLine.employee_id))
    recs = {r.employee_id: r for r in db.scalars(select(PayrollRecommendation).where(PayrollRecommendation.period == period))}
    items = []
    for line in lines:
        rec = recs.get(line.employee_id)
        items.append(payroll_line(line) | {"lead_verification": {"choice": rec.choice, "remarks": rec.remarks,
                                                                   "by": rec.reviewer.name if rec.reviewer else None}
                                           if rec else None})
    return {"period": period, "items": items, "total_net": sum(i["net"] for i in items)}


def _line(db, line_id: int) -> PayrollLine:
    return _get(db, PayrollLine, line_id, "Payroll line")


def _done(db, user, line: PayrollLine, action: str, **detail) -> dict:
    audit(db, user, f"payroll.{action}", "payroll_line", line.id, period=line.period, **detail)
    db.commit()
    return payroll_line(line)


@router.post("/payroll/lines/{line_id}/verify", tags=["admin: payroll"])
def verify(line_id: int, user: AdminUser, db: DB):
    line = _line(db, line_id)
    pay.require_status(line, "calculated")
    line.status = "verified"
    return _done(db, user, line, "verify")


@router.post("/payroll/lines/{line_id}/approve", tags=["admin: payroll"])
def approve(line_id: int, user: AdminUser, db: DB):
    line = _line(db, line_id)
    pay.require_status(line, "verified")
    if line.held:
        raise ApiError(409, "PAYROLL_HELD", "Release the hold before approving.")
    line.status = "approved"
    return _done(db, user, line, "approve")


@router.post("/payroll/lines/{line_id}/hold", tags=["admin: payroll"])
def hold(line_id: int, body: PayrollHoldIn, user: AdminUser, db: DB):
    line = _line(db, line_id)
    pay.require_status(line, "calculated", "verified", "approved")
    line.held, line.hold_reason = True, body.reason
    if line.status == "approved":
        line.status = "verified"
    return _done(db, user, line, "hold", reason=body.reason)


@router.post("/payroll/lines/{line_id}/release", tags=["admin: payroll"])
def release(line_id: int, user: AdminUser, db: DB):
    line = _line(db, line_id)
    line.held, line.hold_reason = False, None
    return _done(db, user, line, "release")


@router.post("/payroll/lines/{line_id}/adjust", tags=["admin: payroll"])
def adjust(line_id: int, body: PayrollAdjustIn, user: AdminUser, db: DB):
    line = _line(db, line_id)
    pay.require_status(line, "calculated", "verified")
    line.adjustment, line.adjustment_note = body.amount, body.note
    pay.compute(db, line.employee, line.period, line)
    line.status = "calculated"
    return _done(db, user, line, "adjust", amount=body.amount, note=body.note)


@router.post("/payroll/lines/{line_id}/pay", tags=["admin: payroll"])
def record_payment(line_id: int, body: PayrollPayIn, user: AdminUser, db: DB):
    line = _line(db, line_id)
    pay.require_status(line, "approved")
    if line.held:
        raise ApiError(409, "PAYROLL_HELD", "This payroll line is on hold.")
    line.status, line.payment_ref, line.paid_on = "paid", body.payment_ref, body.paid_on or today_local()
    notify(db, line.employee_id, f"Salary for {line.period} credited", None, "payslip", line.period)
    return _done(db, user, line, "pay", payment_ref=body.payment_ref)


# ---------------------------------------------------------------- settings


@router.get("/settings")
def server_settings():
    """Read-only: the rules this server enforces. They are changed in the backend's .env file."""
    return {
        "timezone": settings.timezone,
        "face_check_enabled": settings.face_check_enabled,
        "face_provider": settings.face_provider,
        "gps_max_age_seconds": settings.gps_max_age_seconds,
        "gps_max_accuracy_m": settings.gps_max_accuracy_m,
        "visit_location_max_age_minutes": settings.visit_location_max_age_minutes,
        "live_stale_minutes": settings.live_stale_minutes,
        "max_upload_mb": settings.max_upload_mb,
        "max_visit_photos": settings.max_visit_photos,
        "access_token_minutes": settings.access_token_minutes,
        "refresh_token_days": settings.refresh_token_days,
        "photo_link_minutes": settings.file_url_minutes,
    }


# ---------------------------------------------------------------- announcements


@router.post("/notifications/broadcast", status_code=201)
def broadcast(body: BroadcastIn, user: AdminUser, db: DB):
    """Send an announcement to every active employee, or to one team."""
    q = select(Employee).where(Employee.status == "active", Employee.role != "admin")
    if body.team_id is not None:
        team = _get(db, Team, body.team_id, "Team")
        q = q.where(Employee.id.in_([m.id for m in team_members(db, team)] + ([team.lead_id] if team.lead_id else [])))
    recipients = list(db.scalars(q))
    for e in recipients:
        notify(db, e.id, body.title, body.body, "announcement", None)
    audit(db, user, "notification.broadcast", "notification", None, title=body.title, team_id=body.team_id,
          recipients=len(recipients))
    db.commit()
    return {"sent": len(recipients)}


# ---------------------------------------------------------------- audit


@router.get("/audit-logs")
def audit_logs(db: DB, entity: str | None = None, actor_id: int | None = None, limit: int = Query(100, ge=1, le=500),
               before_id: int | None = None):
    q = select(AuditLog)
    if entity:
        q = q.where(AuditLog.entity == entity)
    if actor_id:
        q = q.where(AuditLog.actor_id == actor_id)
    if before_id:
        q = q.where(AuditLog.id < before_id)
    rows = list(db.scalars(q.order_by(AuditLog.id.desc()).limit(limit)))
    return {"items": [{"id": r.id, "actor": employee_brief(r.actor), "action": r.action, "entity": r.entity,
                       "entity_id": r.entity_id, "detail": r.detail, "created_at": iso(r.created_at)} for r in rows],
            "next_cursor": str(rows[-1].id) if len(rows) == limit else None}
