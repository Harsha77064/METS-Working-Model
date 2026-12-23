"""Monthly payroll, following the admin dashboard's rules:

net = base pay + fixed earnings + attendance incentive + performance incentive
      - deductions + manual adjustment

- attendance % = paid days (present, late, approved leave) / working days
- achievement % = average of the employee's target achievements
- performance incentive = payout of the matching incentive slab, if the
  attendance minimum is met
"""

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import ApiError
from app.models import DeductionPolicy, Employee, IncentiveRule, PayrollLine, SalaryComponent
from app.core.timeutil import parse_month
from app.services.attendance import count_work_days, day_statuses, totals
from app.services.targets import achievement_pct

LOCKED = ("approved", "paid")


def add_standard_components(db: Session) -> int:
    """Give a new database the usual parts of a salary. Payroll pays the
    attendance bonus and the incentive slabs only through a component, so
    without these they are never paid. Amounts start at 0 for the admin to set.
    Does nothing when there are components already. Caller commits."""
    if db.scalar(select(SalaryComponent.id).limit(1)):
        return 0
    rows = [SalaryComponent(name="Basic pay", kind="earning", calculation="base"),
            SalaryComponent(name="Attendance bonus", kind="earning", calculation="attendance_threshold", amount=0, threshold=90),
            SalaryComponent(name="Performance incentive", kind="earning", calculation="achievement_slab")]
    db.add_all(rows)
    return len(rows)


def _slab(rules: list[IncentiveRule], achievement: float, attendance: float) -> int:
    for rule in sorted(rules, key=lambda r: r.min_achievement, reverse=True):
        upper_ok = rule.max_achievement is None or achievement < rule.max_achievement + 1
        if rule.min_achievement <= achievement and upper_ok:
            return rule.payout if attendance >= rule.min_attendance else 0
    return 0


def compute(db: Session, employee: Employee, period: str, line: PayrollLine | None = None) -> PayrollLine:
    _, start, end = parse_month(period)
    days = day_statuses(db, employee, start, end)
    t = totals(days)
    working = count_work_days(db, employee, start, end)
    paid = t["present"] + t["late"] + t["leave"]
    absences = t["absent"]
    attendance = round(paid / working * 100, 1) if working else 0.0
    achievement = achievement_pct(db, employee, period)

    components = list(db.scalars(select(SalaryComponent).where(SalaryComponent.enabled.is_(True)).order_by(SalaryComponent.id)))
    rules = list(db.scalars(select(IncentiveRule)))
    policies = list(db.scalars(select(DeductionPolicy).where(DeductionPolicy.enabled.is_(True)).order_by(DeductionPolicy.id)))

    base = employee.salary_structure.fixed_amount if employee.salary_structure else 0
    earnings: dict[str, int] = {}
    deductions: dict[str, int] = {}
    attendance_bonus = performance = 0
    base_named = False
    for c in components:
        target = earnings if c.kind == "earning" else deductions
        if c.calculation == "base":
            target[c.name] = base
            base_named = True
        elif c.calculation == "fixed":
            target[c.name] = c.amount
        elif c.calculation == "attendance_threshold":
            amount = c.amount if attendance >= (c.threshold or 0) else 0
            target[c.name] = amount
            if c.kind == "earning":
                attendance_bonus += amount
        elif c.calculation == "achievement_slab":
            amount = _slab(rules, achievement, attendance)
            target[c.name] = amount
            if c.kind == "earning":
                performance += amount
    if not base_named:
        earnings = {"Basic pay": base, **earnings}
    for p in policies:
        deductions[p.name] = p.amount if p.mode == "fixed" else p.amount * absences

    line = line or PayrollLine(employee_id=employee.id, period=period, adjustment=0)
    adjustment = line.adjustment or 0
    if adjustment:
        (earnings if adjustment > 0 else deductions)["Adjustment"] = abs(adjustment)
    total_deductions = sum(v for k, v in deductions.items() if k != "Adjustment")
    gross = sum(v for k, v in earnings.items() if k != "Adjustment")
    line.working_days, line.paid_days, line.absences = working, paid, absences
    line.fixed = base
    line.attendance_pct, line.target_pct = attendance, achievement
    line.performance, line.attendance_bonus = performance, attendance_bonus
    line.deductions = total_deductions
    line.net = gross - total_deductions + adjustment
    line.breakdown = {"earnings": earnings, "deductions": deductions}
    return line


def calculate_period(db: Session, period: str) -> dict:
    parse_month(period)
    employees = db.scalars(select(Employee).where(Employee.status == "active", Employee.role != "admin").order_by(Employee.id))
    existing = {l.employee_id: l for l in db.scalars(select(PayrollLine).where(PayrollLine.period == period))}
    calculated, locked, skipped = 0, 0, []
    for emp in employees:
        if emp.salary_structure_id is None:
            skipped.append({"employee_id": emp.id, "code": emp.code, "reason": "No salary structure assigned"})
            continue
        line = existing.get(emp.id)
        if line and line.status in LOCKED:
            locked += 1
            continue
        line = compute(db, emp, period, line)
        line.status = "calculated"
        db.add(line)
        calculated += 1
    db.commit()
    return {"period": period, "calculated": calculated, "locked": locked, "skipped": skipped}


def require_status(line: PayrollLine, *allowed: str) -> None:
    if line.status not in allowed:
        raise ApiError(409, "PAYROLL_STATE", f"This payroll line is {line.status}; that action isn't allowed now.")
