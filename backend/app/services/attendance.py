from collections import Counter
from dataclasses import dataclass
from datetime import date, datetime, timedelta

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.errors import ApiError
from app.services.face import verify_face
from app.models import Employee, Holiday, LeaveRequest, Shift, Visit
from app.schemas import GeoIn
from app.core.timeutil import as_utc, daterange, local_date, local_day_bounds, local_time, now_utc, parse_hhmm, today_local

DEFAULT_WORK_DAYS = {1, 2, 3, 4, 5, 6}


def check_geo(geo: GeoIn) -> None:
    """Reject GPS readings that are stale, from the future or too inaccurate."""
    now = now_utc()
    taken = as_utc(geo.time)
    if taken > now + timedelta(seconds=60):
        raise ApiError(422, "LOCATION_CLOCK_SKEW", "Your phone's clock is ahead. Please set the correct time.")
    if (now - taken).total_seconds() > settings.gps_max_age_seconds:
        raise ApiError(422, "LOCATION_STALE", "Your location is out of date. Please refresh GPS and try again.")
    if geo.accuracy_m is not None and geo.accuracy_m > settings.gps_max_accuracy_m:
        raise ApiError(
            422, "LOCATION_INACCURATE",
            f"GPS accuracy is {geo.accuracy_m:.0f} m. Move to an open area and try again.",
        )


def open_shift(db: Session, employee_id: int) -> Shift | None:
    return db.scalar(select(Shift).where(Shift.employee_id == employee_id, Shift.check_out_at.is_(None)))


def shift_on(db: Session, employee_id: int, day: date) -> Shift | None:
    return db.scalar(select(Shift).where(Shift.employee_id == employee_id, Shift.work_date == day))


def check_in(db: Session, employee: Employee, geo: GeoIn, selfie: tuple[bytes, str] | None) -> Shift:
    """`selfie` is None when the face check is switched off."""
    check_geo(geo)
    if open_shift(db, employee.id):
        raise ApiError(409, "ACTIVE_SHIFT_EXISTS", "You are already checked in.")
    today = today_local()
    if shift_on(db, employee.id, today):
        raise ApiError(409, "ALREADY_CHECKED_IN", "You have already checked in and out today.")

    capture_id = None
    if selfie is not None:
        face = verify_face(db, employee, selfie[0], selfie[1], "attendance_check_in")
        if not face.matched:
            db.commit()  # keep the failed capture for review
            raise ApiError(422, "FACE_NOT_MATCHED", "Your face did not match. Please try again.")
        capture_id = face.capture.id

    now = now_utc()
    shift_start = parse_hhmm(employee.team.shift_start if employee.team else "09:30")
    shift = Shift(
        employee_id=employee.id,
        work_date=today,
        status="late" if local_time(now) > shift_start else "present",
        check_in_at=now,
        check_in_lat=geo.latitude,
        check_in_lon=geo.longitude,
        check_in_accuracy_m=geo.accuracy_m,
        check_in_place=geo.place,
        check_in_capture_id=capture_id,
    )
    db.add(shift)
    try:
        db.commit()
    except IntegrityError:
        db.rollback()
        raise ApiError(409, "ACTIVE_SHIFT_EXISTS", "You are already checked in.")
    return shift


def check_out(db: Session, employee: Employee, geo: GeoIn | None, selfie: tuple[bytes, str] | None,
              shift_id: int | None = None) -> Shift:
    shift = open_shift(db, employee.id)
    if shift is None or (shift_id is not None and shift.id != shift_id):
        raise ApiError(409, "NO_ACTIVE_SHIFT", "You are not checked in.")
    if geo is not None:
        check_geo(geo)
    capture_id = None
    if selfie is not None:
        face = verify_face(db, employee, selfie[0], selfie[1], "attendance_check_out")
        if not face.matched:
            db.commit()
            raise ApiError(422, "FACE_NOT_MATCHED", "Your face did not match. Please try again.")
        capture_id = face.capture.id
    now = now_utc()
    shift.check_out_at = now
    shift.worked_seconds = int((now - as_utc(shift.check_in_at)).total_seconds())
    shift.check_out_capture_id = capture_id
    if geo is not None:
        shift.check_out_lat, shift.check_out_lon, shift.check_out_accuracy_m = geo.latitude, geo.longitude, geo.accuracy_m
    db.commit()
    return shift


# ---------------------------------------------------------------- day statuses


@dataclass
class DayStatus:
    date: date
    status: str  # present | late | leave | absent
    shift: Shift | None = None
    visits: int = 0


def work_days_of(employee: Employee) -> set[int]:
    return employee.team.work_day_set if employee.team else DEFAULT_WORK_DAYS


def holidays_between(db: Session, start: date, end: date) -> set[date]:
    return set(db.scalars(select(Holiday.date).where(Holiday.date.between(start, end))))


def is_work_day(day: date, work_days: set[int], holidays: set[date]) -> bool:
    return day.isoweekday() in work_days and day not in holidays


def day_statuses(db: Session, employee: Employee, start: date, end: date) -> list[DayStatus]:
    """Status for each day in range, newest first. Days off, future days and
    today without a check-in are left out."""
    today = today_local()
    end = min(end, today)
    if end < start:
        return []
    shifts = {s.work_date: s for s in db.scalars(
        select(Shift).where(Shift.employee_id == employee.id, Shift.work_date.between(start, end)))}
    leaves = db.scalars(select(LeaveRequest).where(
        LeaveRequest.employee_id == employee.id, LeaveRequest.status == "approved",
        LeaveRequest.start_date <= end, LeaveRequest.end_date >= start)).all()
    leave_days = {d for lv in leaves for d in daterange(max(lv.start_date, start), min(lv.end_date, end))}
    holidays = holidays_between(db, start, end)
    work_days = work_days_of(employee)

    lo, hi = local_day_bounds(start, end)
    visit_counts = Counter(
        local_date(created) for created in db.scalars(
            select(Visit.created_at).where(
                Visit.employee_id == employee.id, Visit.status != "draft",
                Visit.created_at >= lo, Visit.created_at < hi))
    )
    joined = employee.joined_on or date.min
    out: list[DayStatus] = []
    for day in daterange(start, end):
        if day in shifts:
            out.append(DayStatus(day, shifts[day].status, shifts[day], visit_counts[day]))
        elif day in leave_days and is_work_day(day, work_days, holidays):
            out.append(DayStatus(day, "leave"))
        elif is_work_day(day, work_days, holidays) and day < today and day >= joined:
            out.append(DayStatus(day, "absent"))
    out.reverse()
    return out


def count_work_days(db: Session, employee: Employee, start: date, end: date) -> int:
    holidays = holidays_between(db, start, end)
    work_days = work_days_of(employee)
    joined = employee.joined_on or date.min
    return sum(1 for d in daterange(max(start, joined), end) if is_work_day(d, work_days, holidays))


def totals(days: list[DayStatus]) -> dict[str, int]:
    counts = Counter(d.status for d in days)
    return {k: counts.get(k, 0) for k in ("present", "late", "leave", "absent")}


def worked_seconds(shift: Shift, now: datetime | None = None) -> int:
    if shift.worked_seconds is not None:
        return shift.worked_seconds
    return int(((now or now_utc()) - as_utc(shift.check_in_at)).total_seconds())
