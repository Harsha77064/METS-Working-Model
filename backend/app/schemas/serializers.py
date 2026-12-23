"""Turn rows into the JSON the apps read. Field names follow
BACKEND_HANDOVER.md (Executive app) and README-backend-handoff.md (Team Lead)."""

from fastapi import Request
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models import ROLE_LABELS, Employee, PayrollLine, Shift, Visit
from app.services.attendance import DayStatus, worked_seconds
from app.services.visits import FLAG_LABELS, PURPOSES, allowed_actions
from app.services.storage import signed_url
from app.core.timeutil import iso


def mask_phone(phone: str | None) -> str | None:
    if not phone:
        return None
    digits = [i for i, ch in enumerate(phone) if ch.isdigit()]
    hide = set(digits[4:-3]) if len(digits) > 7 else set()
    return "".join("X" if i in hide else ch for i, ch in enumerate(phone))


def employee_brief(e: Employee | None) -> dict | None:
    if e is None:
        return None
    return {"id": e.id, "code": e.code, "name": e.name, "role": e.role}


def employee_me(e: Employee) -> dict:
    """Executive app: GET /me."""
    team = e.team
    return {
        "id": e.id,
        "employee_id": e.code,
        "name": e.name,
        "role": ROLE_LABELS.get(e.role, e.role),
        "role_code": e.role,
        "mobile": mask_phone(e.phone),
        "joined": e.joined_on.isoformat() if e.joined_on else None,
        "team_lead": team.lead.name if team and team.lead and team.lead_id != e.id else None,
        "territory": e.territory,
        "shift_start": team.shift_start if team else "09:30",
        "shift_end": team.shift_end if team else "18:30",
        "team": {"id": team.id, "name": team.name} if team else None,
        "face_check_required": settings.face_check_enabled,
    }


def employee_admin(e: Employee) -> dict:
    team = e.team
    return {
        "id": e.id,
        "code": e.code,
        "name": e.name,
        "email": e.email,
        "phone": e.phone,
        "alternate_phone": e.alternate_phone,
        "blood_group": e.blood_group,
        "role": e.role,
        "role_label": ROLE_LABELS.get(e.role, e.role),
        "team": {"id": team.id, "name": team.name} if team else None,
        "lead": employee_brief(team.lead) if team and team.lead_id != e.id else None,
        "territory": e.territory,
        "joined_on": e.joined_on.isoformat() if e.joined_on else None,
        "status": e.status,
        "face_enrolled": e.face_reference_path is not None,
        "bank_account_last4": e.bank_account_last4,
        "salary_structure_id": e.salary_structure_id,
    }


def geo_of(lat, lon, acc, time, place=None, address=None) -> dict | None:
    if lat is None or lon is None:
        return None
    out = {"latitude": lat, "longitude": lon, "accuracy_m": acc, "time": iso(time)}
    if place:
        out["place"] = place
    if address:
        out["address"] = address
    return out


def shift(s: Shift) -> dict:
    """Team Lead app: shift record."""
    return {
        "id": s.id,
        "employee_id": s.employee_id,
        "work_date": s.work_date.isoformat(),
        "status": "open" if s.check_out_at is None else s.status,
        "attendance_status": s.status,
        "check_in_at": iso(s.check_in_at),
        "check_out_at": iso(s.check_out_at),
        "check_in_location": geo_of(s.check_in_lat, s.check_in_lon, s.check_in_accuracy_m, s.check_in_at, s.check_in_place),
        "worked_seconds": worked_seconds(s),
        "face_verified": s.check_in_capture_id is not None,
    }


def attendance_day(d: DayStatus) -> dict:
    """Executive app: Attendance day."""
    s = d.shift
    out: dict = {"date": d.date.isoformat(), "status": d.status}
    if s is not None:
        out["check_in"] = iso(s.check_in_at)
        out["check_out"] = iso(s.check_out_at)
        out["details"] = f"{d.visits} visit{'s' if d.visits != 1 else ''} · GPS verified"
        out["geo"] = geo_of(s.check_in_lat, s.check_in_lon, s.check_in_accuracy_m, s.check_in_at, s.check_in_place)
        out["worked_seconds"] = worked_seconds(s)
    return out


def visit(db: Session, request: Request, v: Visit, viewer: Employee) -> dict:
    status = v.status
    # The Executive app knows draft/pending/approved/correction/rejected only.
    # To its author an escalated visit is still waiting for a decision.
    if status == "escalated" and viewer.id == v.employee_id:
        status = "pending"
    history = []
    for ev in v.events:
        item = {"title": ev.title, "by": ev.actor.name if ev.actor else "System", "time": iso(ev.created_at)}
        to_status = "pending" if ev.to_status == "escalated" and viewer.id == v.employee_id else ev.to_status
        if to_status:
            item["status"] = to_status
        item["note"] = ev.note
        if ev.reason_code:
            item["reason_code"] = ev.reason_code
        history.append(item)
    return {
        "id": v.code,
        "db_id": v.id,
        "outlet_name": v.outlet_name,
        "area": v.area,
        "outlet_type": v.outlet_type,
        "status": status,
        "created_at": iso(v.created_at),
        "submitted_at": iso(v.submitted_at),
        "location": v.address or v.place,
        "geo": geo_of(v.latitude, v.longitude, v.accuracy_m, v.geo_time, v.place, v.address),
        "purpose": PURPOSES.get(v.purpose, v.purpose),
        "purpose_code": v.purpose,
        "contact_person": v.contact_person,
        "notes": v.notes,
        "team_lead_comment": v.reviewer_comment,
        "reason_code": v.last_reason_code,
        "photos": [{"id": p.id, "url": signed_url(request, "visit-photo", p.id), "label": p.label} for p in v.photos],
        "order_value": v.order_value,
        "history": history,
        "employee": employee_brief(v.employee),
        "flags": [{"code": f, "message": FLAG_LABELS.get(f, f)} for f in (v.flags or [])],
        "version": v.version,
        "allowed_actions": allowed_actions(db, viewer, v),
    }


def payroll_line(line: PayrollLine) -> dict:
    return {
        "id": line.id,
        "employee": employee_brief(line.employee),
        "period": line.period,
        "working_days": line.working_days,
        "paid_days": line.paid_days,
        "absences": line.absences,
        "fixed": line.fixed,
        "attendance_pct": line.attendance_pct,
        "target_pct": line.target_pct,
        "performance": line.performance,
        "attendance_bonus": line.attendance_bonus,
        "deductions": line.deductions,
        "adjustment": line.adjustment,
        "adjustment_note": line.adjustment_note,
        "net": line.net,
        "breakdown": line.breakdown,
        "status": line.status,
        "held": line.held,
        "hold_reason": line.hold_reason,
        "payment_ref": line.payment_ref,
        "paid_on": line.paid_on.isoformat() if line.paid_on else None,
    }


def payslip(line: PayrollLine) -> dict:
    """Executive app: Payslip."""
    return {
        "month": f"{line.period}-01",
        "credited_on": line.paid_on.isoformat() if line.paid_on else None,
        "account_ending": line.employee.bank_account_last4,
        "earnings": line.breakdown.get("earnings", {}),
        "deductions": line.breakdown.get("deductions", {}),
        "paid_days": line.paid_days,
        "working_days": line.working_days,
        "net": line.net,
    }
