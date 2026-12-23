"""Team Lead routes (README-backend-handoff.md). Admins may call them too,
with every team in scope."""

from datetime import date, timedelta

from fastapi import APIRouter, Query, Request
from sqlalchemy import func, select

from app.services.audit import audit, notify
from app.core.config import settings
from app.core.errors import ApiError, not_found
from app.models import Employee, LocationPoint, PayrollRecommendation, Shift, Team, Visit
from app.schemas import RecommendationIn, ReviewAction, ReviewIn
from app.core.security import DB, LeadUser
from app.schemas.serializers import attendance_day, employee_brief, mask_phone, visit as visit_json
from app.services import attendance as att
from app.services.scope import led_team_ids, resolve_team, scoped_employee, team_members
from app.services.targets import METRICS, achievement_pct, assignments, progress
from app.services.visits import get_visit, review
from app.core.timeutil import as_utc, iso, local_day_bounds, now_utc, parse_month, previous_month, today_local

router = APIRouter(tags=["team lead"])


def _day_status(db, emp: Employee, day: date) -> tuple[str, Shift | None]:
    days = att.day_statuses(db, emp, day, day)
    if days:
        return days[0].status, days[0].shift
    return ("not_in", None) if day == today_local() else ("off", None)


def _latest_point(db, emp: Employee, s: Shift | None) -> dict | None:
    """Latest position, only while the employee is on an open shift."""
    if s is None or s.check_out_at is not None:
        return None
    p = db.scalar(select(LocationPoint).where(LocationPoint.shift_id == s.id).order_by(LocationPoint.captured_at.desc()).limit(1))
    lat, lon, acc, at = (p.latitude, p.longitude, p.accuracy_m, p.captured_at) if p else \
        (s.check_in_lat, s.check_in_lon, s.check_in_accuracy_m, s.check_in_at)
    stale = now_utc() - as_utc(at) > timedelta(minutes=settings.live_stale_minutes)
    return {"latitude": lat, "longitude": lon, "accuracy_m": acc, "captured_at": iso(at),
            "freshness": "stale" if stale else "live"}


def _visit_counts(db, emp_ids: list[int], day: date) -> dict[int, dict[str, int]]:
    lo, hi = local_day_bounds(day, day)
    out: dict[int, dict[str, int]] = {i: {"submitted": 0, "approved": 0} for i in emp_ids}
    for eid, status in db.execute(select(Visit.employee_id, Visit.status).where(
            Visit.employee_id.in_(emp_ids), Visit.status != "draft", Visit.created_at >= lo, Visit.created_at < hi)):
        out[eid]["submitted"] += 1
        out[eid]["approved"] += status == "approved"
    return out


# ---------------------------------------------------------------- dashboard and team


@router.get("/dashboard/team-lead")
def dashboard(user: LeadUser, db: DB, team_id: int | None = None, day: date | None = Query(None, alias="date")):
    team = resolve_team(db, user, team_id)
    day = day or today_local()
    members = team_members(db, team)
    ids = [m.id for m in members]
    statuses = {m.id: _day_status(db, m, day)[0] for m in members}
    counts = {k: sum(1 for s in statuses.values() if s == k) for k in ("present", "late", "leave", "absent", "not_in")}
    visits = _visit_counts(db, ids, day)
    pending = db.scalar(select(func.count()).select_from(Visit).where(Visit.employee_id.in_(ids), Visit.status == "pending")) or 0
    flagged = list(db.scalars(select(Visit).where(Visit.employee_id.in_(ids), Visit.status == "pending")
                              .order_by(Visit.submitted_at)))
    flagged = [v for v in flagged if v.flags]
    period = f"{day.year}-{day.month:02d}"
    rows = [progress(db, a) for m in members for a in assignments(db, m.id, period) if a.metric == "eligible_visits"]
    pay_period = previous_month(period)
    done = db.scalar(select(func.count()).select_from(PayrollRecommendation).where(
        PayrollRecommendation.employee_id.in_(ids), PayrollRecommendation.period == pay_period)) or 0
    return {
        "date": day.isoformat(),
        "timezone": settings.timezone,
        "team": {"id": team.id, "name": team.name},
        "headcount": len(members),
        "attendance": counts,
        "visits": {"scheduled": len(members) * team.daily_visit_target,
                   "completed": sum(v["submitted"] for v in visits.values()),
                   "approved": sum(v["approved"] for v in visits.values())},
        "pending_reviews": pending,
        "warnings": len(flagged),
        "targets": {"metric": "eligible_visits", "achieved": sum(r["achieved"] for r in rows),
                    "target": sum(r["target"] for r in rows)},
        "payroll": {"period": pay_period, "recommendations_open": max(len(members) - done, 0)},
        "attention": [{"type": "flagged_visit", "visit_id": v.code, "employee": employee_brief(v.employee),
                       "outlet_name": v.outlet_name, "flags": v.flags} for v in flagged[:10]],
    }


@router.get("/teams")
def my_teams(user: LeadUser, db: DB):
    teams = [db.get(Team, i) for i in led_team_ids(db, user)]
    return [{"id": t.id, "name": t.name, "headcount": len(team_members(db, t)), "territories": t.territories,
             "shift_start": t.shift_start, "shift_end": t.shift_end} for t in teams]


@router.get("/teams/{team_id}/members")
def members(team_id: int, user: LeadUser, db: DB, day: date | None = Query(None, alias="date"),
            attendance_status: str | None = None):
    team = resolve_team(db, user, team_id)
    day = day or today_local()
    people = team_members(db, team)
    visits = _visit_counts(db, [m.id for m in people], day)
    items, totals = [], {}
    for m in people:
        status, s = _day_status(db, m, day)
        totals[status] = totals.get(status, 0) + 1
        # The app's "Not in" filter covers leave, absent and not yet checked in.
        if attendance_status and not (status == attendance_status or
                                      (attendance_status == "not_in" and status in ("leave", "absent", "not_in"))):
            continue
        items.append({"id": m.id, "code": m.code, "name": m.name, "role": m.role, "territory": m.territory,
                      "attendance_status": status, "check_in_at": iso(s.check_in_at) if s else None,
                      "visits": visits[m.id], "latest_location": _latest_point(db, m, s)})
    return {"items": items, "next_cursor": None, "headcount": len(people), "totals": totals}


@router.get("/employees/{employee_id}")
def employee_detail(employee_id: int, user: LeadUser, db: DB):
    emp = scoped_employee(db, user, employee_id)
    today = today_local()
    period, start, end = parse_month(None)
    status, s = _day_status(db, emp, today)
    month_days = att.day_statuses(db, emp, start, end)
    by_status = dict(db.execute(select(Visit.status, func.count()).where(
        Visit.employee_id == emp.id, Visit.status != "draft").group_by(Visit.status)).all())
    return {
        "id": emp.id, "code": emp.code, "name": emp.name, "role": emp.role, "territory": emp.territory,
        "mobile": mask_phone(emp.phone), "team": {"id": emp.team.id, "name": emp.team.name} if emp.team else None,
        "today": {"attendance_status": status, "shift": attendance_day(att.DayStatus(today, status, s)) if s else None,
                  "latest_location": _latest_point(db, emp, s)},
        "month": {"period": period, "totals": att.totals(month_days)},
        "visits": by_status,
        "targets": [progress(db, a) for a in assignments(db, emp.id, period)],
    }


@router.get("/attendance/team")
def team_attendance(user: LeadUser, db: DB, team_id: int | None = None, employee_id: int | None = None,
                    from_: date | None = Query(None, alias="from"), to: date | None = None):
    team = resolve_team(db, user, team_id)
    end = to or today_local()
    start = from_ or end.replace(day=1)
    if (end - start).days > 92:
        raise ApiError(422, "VALIDATION_ERROR", "Choose a range of at most 3 months.")
    people = team_members(db, team)
    if employee_id is not None:
        people = [p for p in people if p.id == employee_id]
        if not people:
            raise not_found("Employee")
    items = []
    for p in people:
        for d in att.day_statuses(db, p, start, end):
            items.append({"employee": employee_brief(p), **attendance_day(d)})
    items.sort(key=lambda i: (i["date"], i["employee"]["name"]), reverse=True)
    return {"items": items, "next_cursor": None}


@router.get("/tracking/live")
def live(user: LeadUser, db: DB, team_id: int | None = None):
    team = resolve_team(db, user, team_id)
    today = today_local()
    items = []
    for m in team_members(db, team):
        status, s = _day_status(db, m, today)
        point = _latest_point(db, m, s)
        reason = None if point else ("leave" if status == "leave" else "off_duty")
        items.append({"employee": employee_brief(m), "attendance_status": status, "location": point,
                      "visibility": "visible" if point else reason})
    return {"team": {"id": team.id, "name": team.name}, "items": items, "stale_after_minutes": settings.live_stale_minutes}


# ---------------------------------------------------------------- reviews


@router.get("/approvals/pending")
def pending(request: Request, user: LeadUser, db: DB, team_id: int | None = None, employee_id: int | None = None):
    teams = [resolve_team(db, user, team_id).id] if team_id else led_team_ids(db, user)
    statuses = ["pending", "escalated"] if user.role == "admin" else ["pending"]
    q = (select(Visit).join(Visit.employee).where(Employee.team_id.in_(teams), Visit.status.in_(statuses),
                                                  Visit.employee_id != user.id).order_by(Visit.submitted_at))
    if employee_id:
        q = q.where(Visit.employee_id == employee_id)
    items = [visit_json(db, request, v, user) for v in db.scalars(q)]
    return {"items": items, "next_cursor": None, "count": len(items),
            "flagged": sum(1 for i in items if i["flags"])}


@router.post("/approvals/{ref}/{action}")
def decide(ref: str, action: ReviewAction, body: ReviewIn, request: Request, user: LeadUser, db: DB):
    v = get_visit(db, user, ref)
    if v.status == "draft":
        raise not_found("Visit")
    v = review(db, user, v, action, body.expected_version, body.reason_code, body.notes)
    return visit_json(db, request, v, user)


# ---------------------------------------------------------------- targets and performance


@router.get("/targets/achievement")
def achievement(user: LeadUser, db: DB, team_id: int | None = None, period: str | None = None,
                employee_id: int | None = None):
    team = resolve_team(db, user, team_id)
    period, start, end = parse_month(period)
    people = team_members(db, team)
    if employee_id is not None:
        people = [p for p in people if p.id == employee_id]
    per_employee = [{"employee": employee_brief(p), "targets": [progress(db, a) for a in assignments(db, p.id, period)]}
                    for p in people]
    team_totals = {}
    for row in per_employee:
        for t in row["targets"]:
            agg = team_totals.setdefault(t["metric"], {"metric": t["metric"], "label": METRICS[t["metric"]]["label"],
                                                       "unit": t["unit"], "achieved": 0.0, "target": 0.0})
            agg["achieved"] += t["achieved"]
            agg["target"] += t["target"]
    for agg in team_totals.values():
        agg["remaining"] = max(agg["target"] - agg["achieved"], 0)
        agg["achievement_pct"] = round(agg["achieved"] / agg["target"] * 100, 1) if agg["target"] else 0.0
    return {"period": period, "from": start.isoformat(), "to": end.isoformat(),
            "team": list(team_totals.values()), "employees": per_employee}


def _recommendation(r: PayrollRecommendation | None) -> dict | None:
    if r is None:
        return None
    return {"id": r.id, "choice": r.choice, "remarks": r.remarks, "reviewer": employee_brief(r.reviewer),
            "submitted_at": iso(r.created_at), "status": "submitted"}


def _performance(db, emp: Employee, period: str) -> dict:
    _, start, end = parse_month(period)
    days = att.day_statuses(db, emp, start, end)
    t = att.totals(days)
    lo, hi = local_day_bounds(start, end)
    by_status = dict(db.execute(select(Visit.status, func.count()).where(
        Visit.employee_id == emp.id, Visit.created_at >= lo, Visit.created_at < hi, Visit.status != "draft")
        .group_by(Visit.status)).all())
    rec = db.scalar(select(PayrollRecommendation).where(PayrollRecommendation.employee_id == emp.id,
                                                        PayrollRecommendation.period == period))
    return {
        "employee": employee_brief(emp),
        "period": period,
        "attendance": {"paid_days": t["present"] + t["late"] + t["leave"],
                       "scheduled_days": att.count_work_days(db, emp, start, end), **t},
        "targets": [progress(db, a) for a in assignments(db, emp.id, period)],
        "achievement_pct": achievement_pct(db, emp, period),
        "visits": {"approved": by_status.get("approved", 0), "rejected": by_status.get("rejected", 0),
                   "pending": by_status.get("pending", 0) + by_status.get("escalated", 0),
                   "correction": by_status.get("correction", 0)},
        "recommendation": _recommendation(rec),
    }


@router.get("/reports/performance")
def performance_report(user: LeadUser, db: DB, team_id: int | None = None, period: str | None = None):
    """Defaults to last month, the month whose payroll leads verify."""
    team = resolve_team(db, user, team_id)
    period = parse_month(period or previous_month(parse_month(None)[0]))[0]
    items = [_performance(db, m, period) for m in team_members(db, team)]
    return {"period": period, "team": {"id": team.id, "name": team.name}, "items": items, "next_cursor": None,
            "recommendations": {"submitted": sum(1 for i in items if i["recommendation"]), "required": len(items)}}


@router.get("/employees/{employee_id}/performance")
def employee_performance(employee_id: int, user: LeadUser, db: DB, period: str | None = None):
    emp = scoped_employee(db, user, employee_id)
    return _performance(db, emp, parse_month(period or previous_month(parse_month(None)[0]))[0])


@router.post("/payroll/recommendations", summary="Team Lead's monthly payroll verification for one employee")
def recommend(body: RecommendationIn, user: LeadUser, db: DB):
    emp = scoped_employee(db, user, body.employee_id)
    if emp.id == user.id:
        raise ApiError(403, "FORBIDDEN", "You can't verify your own payroll.")
    if body.choice in ("changed", "hold") and not body.remarks:
        raise ApiError(422, "VALIDATION_ERROR", "Add remarks when you change or hold payroll.")
    parse_month(body.period)
    exists = db.scalar(select(PayrollRecommendation).where(PayrollRecommendation.employee_id == emp.id,
                                                           PayrollRecommendation.period == body.period))
    if exists:
        raise ApiError(409, "RECOMMENDATION_EXISTS", "Payroll for this month is already verified.")
    rec = PayrollRecommendation(employee_id=emp.id, period=body.period, choice=body.choice,
                                remarks=body.remarks, reviewer_id=user.id)
    db.add(rec)
    audit(db, user, "payroll.recommend", "employee", emp.id, period=body.period, choice=body.choice)
    for admin_id in db.scalars(select(Employee.id).where(Employee.role == "admin", Employee.status == "active")):
        if body.choice != "calculated":
            notify(db, admin_id, f"Payroll {body.choice} for {emp.name} ({body.period})", body.remarks, "employee", emp.id)
    db.commit()
    db.refresh(rec)
    return _recommendation(rec) | {"employee_id": emp.id, "period": rec.period}
