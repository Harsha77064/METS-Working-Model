"""Target actuals are always calculated from approved visits and attendance,
so an approval counts exactly once and pending/rejected visits never count."""

from collections import Counter
from datetime import date

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.models import Employee, TargetAssignment, Visit
from app.core.timeutil import daterange, local_date, local_day_bounds, parse_month
from app.services.attendance import day_statuses

METRICS: dict[str, dict] = {
    "eligible_visits": {"label": "Field visits", "unit": "visits", "is_money": False},
    "sales": {"label": "Sales value", "unit": "INR", "is_money": True},
    "new_outlets": {"label": "New outlets", "unit": "outlets", "is_money": False},
    "collections": {"label": "Collections", "unit": "visits", "is_money": False},
    "attendance_days": {"label": "Attendance", "unit": "days", "is_money": False},
    "custom": {"label": "Custom", "unit": None, "is_money": False},
}


def _approved(employee_ids: list[int], start: date, end: date):
    lo, hi = local_day_bounds(start, end)
    return (Visit.employee_id.in_(employee_ids), Visit.status == "approved",
            Visit.created_at >= lo, Visit.created_at < hi)


def actual(db: Session, employee: Employee, metric: str, period: str, manual: float | None = None) -> float:
    _, start, end = parse_month(period)
    where = _approved([employee.id], start, end)
    if metric == "eligible_visits":
        return float(db.scalar(select(func.count()).select_from(Visit).where(*where)) or 0)
    if metric == "sales":
        return float(db.scalar(select(func.coalesce(func.sum(Visit.order_value), 0)).where(*where)) or 0)
    if metric == "new_outlets":
        return float(db.scalar(select(func.count()).select_from(Visit).where(*where, Visit.purpose == "new_outlet")) or 0)
    if metric == "collections":
        return float(db.scalar(select(func.count()).select_from(Visit).where(*where, Visit.purpose == "collections")) or 0)
    if metric == "attendance_days":
        return float(sum(1 for d in day_statuses(db, employee, start, end) if d.status in ("present", "late")))
    return float(manual or 0)


def assignments(db: Session, employee_id: int, period: str) -> list[TargetAssignment]:
    return list(db.scalars(select(TargetAssignment).where(
        TargetAssignment.employee_id == employee_id, TargetAssignment.period == period).order_by(TargetAssignment.id)))


def progress(db: Session, a: TargetAssignment) -> dict:
    meta = METRICS[a.metric]
    achieved = actual(db, a.employee, a.metric, a.period, a.manual_actual)
    return {
        "id": a.id,
        "employee_id": a.employee_id,
        "metric": a.metric,
        "label": a.label or meta["label"],
        "unit": meta["unit"],
        "is_money": meta["is_money"],
        "period": a.period,
        "target": a.target,
        "achieved": achieved,
        "remaining": max(a.target - achieved, 0),
        "achievement_pct": round(achieved / a.target * 100, 1) if a.target else 0.0,
    }


def achievement_pct(db: Session, employee: Employee, period: str) -> float:
    """Average achievement across the employee's targets (0 when none)."""
    rows = [progress(db, a) for a in assignments(db, employee.id, period)]
    return round(sum(r["achievement_pct"] for r in rows) / len(rows), 1) if rows else 0.0


def executive_report(db: Session, employee: Employee, period: str) -> dict:
    """The Executive app's target screen."""
    _, start, end = parse_month(period)
    rows = [progress(db, a) for a in assignments(db, employee.id, period)]
    sales = next((r for r in rows if r["metric"] == "sales"), None)

    def target(r: dict) -> dict:
        out = {"label": r["label"], "achieved": r["achieved"], "goal": r["target"], "is_money": r["is_money"]}
        if r["unit"] and not r["is_money"]:
            out["unit"] = r["unit"]
        return out

    lo, hi = local_day_bounds(start, end)
    weeks: Counter = Counter()
    for created in db.scalars(select(Visit.created_at).where(
            Visit.employee_id == employee.id, Visit.status != "draft", Visit.created_at >= lo, Visit.created_at < hi)):
        weeks[tuple(local_date(created).isocalendar())[:2]] += 1
    # (ISO year, week) for every week touching the month, oldest first.
    week_keys = sorted({tuple(d.isocalendar())[:2] for d in daterange(start, end)})
    return {
        "month": start.isoformat(),
        "sales": target(sales) if sales else {"label": "Sales value", "achieved": actual(db, employee, "sales", period), "goal": 0, "is_money": True},
        "targets": [target(r) for r in rows if r["metric"] != "sales"],
        "visits_per_week": [{"week": f"W{w}", "visits": weeks.get((y, w), 0)} for y, w in week_keys],
    }
