from datetime import timedelta

from fastapi import UploadFile
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.services.audit import audit, notify
from app.core.config import settings
from app.core.errors import ApiError, not_found
from app.models import Employee, Team, Visit, VisitEvent, VisitPhoto
from app.schemas import VisitIn
from app.services.storage import delete_file, photo_id_from_url, read_image, save_image
from app.core.timeutil import as_utc, now_utc
from app.services.attendance import open_shift
from app.services.scope import can_see_employee

PURPOSES = {
    "order_booking": "Order booking",
    "follow_up": "Follow-up",
    "collections": "Collection",
    "new_outlet": "New outlet",
    "other": "Other",
}
_PURPOSE_LOOKUP = {k: k for k in PURPOSES} | {v.lower(): k for k, v in PURPOSES.items()} | {
    "collection": "collections", "followup": "follow_up", "follow up": "follow_up"}

REASONS = {
    "request-correction": {"photo_unclear", "photo_missing", "details_incorrect", "other"},
    "reject": {"outside_assigned_area", "duplicate_visit", "unverifiable_visit", "other"},
    "escalate": {"location_mismatch", "suspicious_photo", "disputed_decision", "other"},
}
FLAG_LABELS = {
    "low_gps_accuracy": "GPS accuracy was low",
    "late_location": "GPS reading was taken long before submission",
}


def purpose_code(value: str) -> str:
    code = _PURPOSE_LOOKUP.get(value.strip().lower())
    if code is None:
        raise ApiError(422, "VALIDATION_ERROR", f"Unknown visit purpose: {value}.")
    return code


def get_visit(db: Session, user: Employee, ref: str) -> Visit:
    """Find a visit by code (FV-2291) or numeric ID, within the user's scope."""
    visit = db.scalar(select(Visit).where(Visit.code == ref)) if not ref.isdigit() else db.get(Visit, int(ref))
    if visit is None or not can_see_employee(db, user, visit.employee):
        raise not_found("Visit")
    return visit


def reviewer_ids(db: Session, author: Employee) -> list[int]:
    """Who reviews this author's visits: their team lead, or admins for a lead's own visits."""
    team = db.get(Team, author.team_id) if author.team_id else None
    if team and team.lead_id and team.lead_id != author.id:
        return [team.lead_id]
    return list(db.scalars(select(Employee.id).where(Employee.role == "admin", Employee.status == "active")))


def _flags(visit: Visit) -> list[str]:
    flags = []
    if visit.accuracy_m is not None and visit.accuracy_m > settings.gps_max_accuracy_m:
        flags.append("low_gps_accuracy")
    if visit.geo_time and now_utc() - as_utc(visit.geo_time) > timedelta(minutes=settings.visit_location_max_age_minutes):
        flags.append("late_location")
    return flags


def _event(visit: Visit, actor: Employee | None, title: str, from_status: str | None,
           reason_code: str | None = None, note: str | None = None) -> None:
    visit.events.append(VisitEvent(actor_id=actor.id if actor else None, title=title, from_status=from_status,
                                   to_status=visit.status, reason_code=reason_code, note=note))


def save_visit(db: Session, author: Employee, data: VisitIn, new_photos: list[UploadFile],
               visit: Visit | None = None) -> Visit:
    """Create or edit a visit, optionally submitting it for approval."""
    if visit is not None:
        if visit.employee_id != author.id:
            raise ApiError(403, "FORBIDDEN", "Only the person who made this visit can change it.")
        if visit.status not in ("draft", "correction"):
            raise ApiError(409, "VISIT_NOT_EDITABLE", "Only drafts and visits sent back for correction can be changed.")
    elif data.client_visit_id:
        existing = db.scalar(select(Visit).where(Visit.employee_id == author.id,
                                                 Visit.client_visit_id == data.client_visit_id))
        if existing is not None:
            return existing  # the phone retried an upload that already worked

    images = [read_image(f) for f in new_photos]
    kept: list[VisitPhoto] = []
    if visit is not None:
        keep_ids = {pid for pid in (photo_id_from_url(u) for u in data.keep_photos) if pid is not None}
        kept = [p for p in visit.photos if p.id in keep_ids]
    if len(kept) + len(images) > settings.max_visit_photos:
        raise ApiError(422, "TOO_MANY_PHOTOS", f"A visit can have at most {settings.max_visit_photos} photos.")
    has_geo = data.geo is not None or (visit is not None and visit.latitude is not None)
    if data.submit:
        if not has_geo:
            raise ApiError(422, "LOCATION_REQUIRED", "Add your GPS location before submitting.")
        if len(kept) + len(images) == 0:
            raise ApiError(422, "PHOTO_REQUIRED", "Add at least one photo before submitting.")

    creating = visit is None
    if creating:
        visit = Visit(employee_id=author.id, status="draft", flags=[], client_visit_id=data.client_visit_id)
        shift = open_shift(db, author.id)
        visit.shift_id = shift.id if shift else None
        db.add(visit)
    else:
        for photo in visit.photos:
            if photo not in kept:
                delete_file(photo.path)
        visit.photos = kept
        visit.version += 1

    visit.outlet_name = data.outlet_name
    visit.outlet_type = data.outlet_type
    visit.area = data.area or (data.geo.place if data.geo else visit.area)
    visit.purpose = purpose_code(data.purpose)
    visit.contact_person = data.contact_person
    visit.notes = data.notes
    visit.order_value = data.order_value
    if data.geo is not None:
        visit.latitude, visit.longitude, visit.accuracy_m = data.geo.latitude, data.geo.longitude, data.geo.accuracy_m
        visit.geo_time, visit.place, visit.address = as_utc(data.geo.time), data.geo.place, data.geo.address
    for i, (raw, ext) in enumerate(images):
        visit.photos.append(VisitPhoto(path=save_image(raw, ext, f"visits/{author.id}"), label=None))
    db.flush()
    if visit.code is None:
        visit.code = f"FV-{2000 + visit.id}"

    previous = visit.status
    if data.submit:
        visit.status = "pending"
        visit.submitted_at = now_utc()
        visit.flags = _flags(visit)
        _event(visit, author, "Resubmitted for approval" if previous == "correction" else "Submitted for approval", previous)
        for rid in reviewer_ids(db, author):
            notify(db, rid, f"Visit {visit.code} needs review", f"{author.name} · {visit.outlet_name}", "visit", visit.code)
    elif creating:
        _event(visit, author, "Saved as draft", None)
    db.commit()
    db.refresh(visit)
    return visit


# ---------------------------------------------------------------- review


def allowed_actions(db: Session, user: Employee, visit: Visit) -> list[str]:
    author = visit.employee
    if user.id == author.id:
        return ["edit", "submit"] if visit.status in ("draft", "correction") else []
    if user.role == "admin":
        if visit.status in ("pending", "escalated"):
            return ["approve", "request-correction", "reject"]
        return []
    if user.role == "team_lead" and visit.status == "pending":
        team = db.get(Team, author.team_id) if author.team_id else None
        if team and team.lead_id == user.id:
            actions = ["request-correction", "reject", "escalate"]
            return actions if visit.flags else ["approve", *actions]
    return []


_TITLES = {
    "approve": ("approved", "Approved"),
    "request-correction": ("correction", "Correction requested"),
    "reject": ("rejected", "Rejected"),
    "escalate": ("escalated", "Escalated to Admin"),
}


def review(db: Session, user: Employee, visit: Visit, action: str, expected_version: int | None,
           reason_code: str | None, notes: str | None) -> Visit:
    if expected_version is not None and expected_version != visit.version:
        raise ApiError(409, "VERSION_CONFLICT", "This visit was changed by someone else. Reload it and try again.")
    if action not in allowed_actions(db, user, visit):
        if visit.employee_id == user.id:
            raise ApiError(403, "FORBIDDEN", "You can't review your own visit.")
        if action == "approve" and visit.flags and visit.status == "pending":
            raise ApiError(409, "VISIT_FLAGGED", "This visit is flagged. Escalate it to Admin or send it back.")
        raise ApiError(409, "VISIT_NOT_REVIEWABLE", "This visit can't be changed in its current state.")
    if action != "approve":
        if reason_code not in REASONS[action]:
            raise ApiError(422, "VALIDATION_ERROR",
                           f"reason_code must be one of: {', '.join(sorted(REASONS[action]))}.")
        if reason_code == "other" and not notes:
            raise ApiError(422, "VALIDATION_ERROR", "Add a note when the reason is 'other'.")

    previous = visit.status
    visit.status, title = _TITLES[action]
    visit.version += 1
    visit.decided_at = now_utc()
    visit.decided_by_id = user.id
    visit.last_reason_code = reason_code
    visit.reviewer_comment = notes
    _event(visit, user, title, previous, reason_code, notes)
    audit(db, user, f"visit.{action}", "visit", visit.code, reason_code=reason_code, notes=notes)
    notify(db, visit.employee_id, f"Visit {visit.code}: {title.lower()}", notes, "visit", visit.code)
    if action == "escalate":
        for rid in db.scalars(select(Employee.id).where(Employee.role == "admin", Employee.status == "active")):
            notify(db, rid, f"Visit {visit.code} escalated", notes, "visit", visit.code)
    elif previous == "escalated":
        team = db.get(Team, visit.employee.team_id) if visit.employee.team_id else None
        if team and team.lead_id:
            notify(db, team.lead_id, f"Admin resolved visit {visit.code}: {title.lower()}", notes, "visit", visit.code)
    db.commit()
    db.refresh(visit)
    return visit
