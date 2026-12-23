"""Database tables.

Text columns hold fixed vocabularies (roles, statuses) instead of PostgreSQL
enums, so adding a value later needs no migration. Allowed values are listed
in the comments and checked in the services.
"""

from datetime import date, datetime
from typing import Any

from sqlalchemy import (
    JSON,
    Boolean,
    Date,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
    func,
    text,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.db import Base

ROLES = ("admin", "team_lead", "executive")
ROLE_LABELS = {"admin": "Admin", "team_lead": "Team Lead", "executive": "Market Executive"}


def _created() -> Mapped[datetime]:
    return mapped_column(DateTime(timezone=True), server_default=func.now())


# ---------------------------------------------------------------- people


class Team(Base):
    __tablename__ = "teams"

    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str] = mapped_column(String(120), unique=True)
    lead_id: Mapped[int | None] = mapped_column(ForeignKey("employees.id", use_alter=True, name="fk_teams_lead_id", ondelete="SET NULL"))
    territories: Mapped[str] = mapped_column(Text, default="")
    shift_start: Mapped[str] = mapped_column(String(5), default="09:30")  # "HH:MM" local time
    shift_end: Mapped[str] = mapped_column(String(5), default="18:30")
    work_days: Mapped[str] = mapped_column(String(20), default="1,2,3,4,5,6")  # ISO weekdays, Mon=1
    daily_visit_target: Mapped[int] = mapped_column(Integer, default=6)
    status: Mapped[str] = mapped_column(String(20), default="active")  # active | inactive
    created_at: Mapped[datetime] = _created()

    lead: Mapped["Employee | None"] = relationship(foreign_keys=[lead_id], post_update=True)
    members: Mapped[list["Employee"]] = relationship(back_populates="team", foreign_keys="Employee.team_id")

    @property
    def work_day_set(self) -> set[int]:
        return {int(d) for d in self.work_days.split(",") if d.strip()}


class Employee(Base):
    __tablename__ = "employees"

    id: Mapped[int] = mapped_column(primary_key=True)
    code: Mapped[str] = mapped_column(String(30), unique=True)  # login ID, e.g. BDE-10427, TL-2041
    name: Mapped[str] = mapped_column(String(120))
    email: Mapped[str | None] = mapped_column(String(200), unique=True)
    phone: Mapped[str | None] = mapped_column(String(30))
    alternate_phone: Mapped[str | None] = mapped_column(String(30))
    blood_group: Mapped[str | None] = mapped_column(String(5))
    role: Mapped[str] = mapped_column(String(20))  # admin | team_lead | executive
    team_id: Mapped[int | None] = mapped_column(ForeignKey("teams.id", ondelete="SET NULL"), index=True)
    territory: Mapped[str | None] = mapped_column(String(120))
    joined_on: Mapped[date | None] = mapped_column(Date)
    status: Mapped[str] = mapped_column(String(20), default="active")  # active | inactive
    password_hash: Mapped[str | None] = mapped_column(String(100))
    face_reference_path: Mapped[str | None] = mapped_column(String(300))
    bank_account_last4: Mapped[str | None] = mapped_column(String(4))
    salary_structure_id: Mapped[int | None] = mapped_column(ForeignKey("salary_structures.id", ondelete="SET NULL"))
    created_at: Mapped[datetime] = _created()

    team: Mapped[Team | None] = relationship(back_populates="members", foreign_keys=[team_id])
    salary_structure: Mapped["SalaryStructure | None"] = relationship()


# ---------------------------------------------------------------- auth


class AuthSession(Base):
    __tablename__ = "auth_sessions"

    id: Mapped[int] = mapped_column(primary_key=True)
    employee_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"), index=True)
    refresh_token_hash: Mapped[str] = mapped_column(String(64), unique=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = _created()


class FaceChallenge(Base):
    """A single-use step between password and face check (or before attendance)."""

    __tablename__ = "face_challenges"

    id: Mapped[str] = mapped_column(String(32), primary_key=True)
    employee_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"), index=True)
    purpose: Mapped[str] = mapped_column(String(30))  # login | attendance_check_in | attendance_check_out
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = _created()


class FaceCapture(Base):
    """A stored selfie and the result of checking it."""

    __tablename__ = "face_captures"

    id: Mapped[int] = mapped_column(primary_key=True)
    employee_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"), index=True)
    purpose: Mapped[str] = mapped_column(String(30))
    path: Mapped[str] = mapped_column(String(300))
    matched: Mapped[bool] = mapped_column(Boolean)
    provider: Mapped[str] = mapped_column(String(30))
    created_at: Mapped[datetime] = _created()


# ---------------------------------------------------------------- attendance


class Shift(Base):
    __tablename__ = "shifts"
    __table_args__ = (
        UniqueConstraint("employee_id", "work_date", name="uq_shift_employee_day"),
        # At most one open shift per employee.
        Index("uq_shift_open", "employee_id", unique=True, postgresql_where=text("check_out_at IS NULL")),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    employee_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"), index=True)
    work_date: Mapped[date] = mapped_column(Date)
    status: Mapped[str] = mapped_column(String(10))  # present | late
    check_in_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    check_in_lat: Mapped[float] = mapped_column(Float)
    check_in_lon: Mapped[float] = mapped_column(Float)
    check_in_accuracy_m: Mapped[float | None] = mapped_column(Float)
    check_in_place: Mapped[str | None] = mapped_column(String(200))
    check_in_capture_id: Mapped[int | None] = mapped_column(ForeignKey("face_captures.id", ondelete="SET NULL"))
    check_out_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    check_out_lat: Mapped[float | None] = mapped_column(Float)
    check_out_lon: Mapped[float | None] = mapped_column(Float)
    check_out_accuracy_m: Mapped[float | None] = mapped_column(Float)
    check_out_capture_id: Mapped[int | None] = mapped_column(ForeignKey("face_captures.id", ondelete="SET NULL"))
    worked_seconds: Mapped[int | None] = mapped_column(Integer)

    employee: Mapped[Employee] = relationship()


class LocationPoint(Base):
    __tablename__ = "location_points"
    __table_args__ = (
        UniqueConstraint("employee_id", "client_event_id", name="uq_location_event"),
        Index("ix_location_employee_time", "employee_id", "captured_at"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    employee_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"))
    shift_id: Mapped[int] = mapped_column(ForeignKey("shifts.id", ondelete="CASCADE"), index=True)
    client_event_id: Mapped[str] = mapped_column(String(64))
    latitude: Mapped[float] = mapped_column(Float)
    longitude: Mapped[float] = mapped_column(Float)
    accuracy_m: Mapped[float | None] = mapped_column(Float)
    captured_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    received_at: Mapped[datetime] = _created()


class LeaveRequest(Base):
    __tablename__ = "leave_requests"

    id: Mapped[int] = mapped_column(primary_key=True)
    employee_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"), index=True)
    start_date: Mapped[date] = mapped_column(Date)
    end_date: Mapped[date] = mapped_column(Date)
    leave_type: Mapped[str] = mapped_column(String(30))  # casual | sick | earned | other
    reason: Mapped[str | None] = mapped_column(Text)
    status: Mapped[str] = mapped_column(String(20), default="pending")  # pending | approved | rejected
    reviewed_by_id: Mapped[int | None] = mapped_column(ForeignKey("employees.id", ondelete="SET NULL"))
    reviewed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    review_note: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = _created()

    employee: Mapped[Employee] = relationship(foreign_keys=[employee_id])


class AttendanceException(Base):
    """Face-verification exceptions and attendance corrections, reviewed by Admin."""

    __tablename__ = "attendance_exceptions"

    id: Mapped[int] = mapped_column(primary_key=True)
    employee_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"), index=True)
    kind: Mapped[str] = mapped_column(String(20))  # face | correction
    work_date: Mapped[date] = mapped_column(Date)
    detail: Mapped[str] = mapped_column(Text)
    status: Mapped[str] = mapped_column(String(20), default="pending")  # pending | approved | rejected
    reviewed_by_id: Mapped[int | None] = mapped_column(ForeignKey("employees.id", ondelete="SET NULL"))
    reviewed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    review_note: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = _created()

    employee: Mapped[Employee] = relationship(foreign_keys=[employee_id])


class Holiday(Base):
    __tablename__ = "holidays"

    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str] = mapped_column(String(120))
    date: Mapped[date] = mapped_column(Date, unique=True)
    type: Mapped[str] = mapped_column(String(30), default="Public")


# ---------------------------------------------------------------- visits


class Visit(Base):
    __tablename__ = "visits"
    __table_args__ = (UniqueConstraint("employee_id", "client_visit_id", name="uq_visit_client_id"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    code: Mapped[str | None] = mapped_column(String(20), unique=True)  # FV-2291, set after insert
    employee_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"), index=True)
    shift_id: Mapped[int | None] = mapped_column(ForeignKey("shifts.id", ondelete="SET NULL"))
    client_visit_id: Mapped[str | None] = mapped_column(String(64))
    outlet_name: Mapped[str] = mapped_column(String(200))
    outlet_type: Mapped[str | None] = mapped_column(String(60))
    area: Mapped[str | None] = mapped_column(String(120))
    purpose: Mapped[str] = mapped_column(String(30))  # order_booking | follow_up | collections | new_outlet | other
    contact_person: Mapped[str | None] = mapped_column(String(120))
    notes: Mapped[str | None] = mapped_column(Text)
    order_value: Mapped[int | None] = mapped_column(Integer)  # whole rupees
    latitude: Mapped[float | None] = mapped_column(Float)
    longitude: Mapped[float | None] = mapped_column(Float)
    accuracy_m: Mapped[float | None] = mapped_column(Float)
    geo_time: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    place: Mapped[str | None] = mapped_column(String(200))
    address: Mapped[str | None] = mapped_column(String(300))
    # draft | pending | correction | approved | rejected | escalated
    status: Mapped[str] = mapped_column(String(20), default="draft", index=True)
    flags: Mapped[list[str]] = mapped_column(JSON, default=list)
    reviewer_comment: Mapped[str | None] = mapped_column(Text)
    last_reason_code: Mapped[str | None] = mapped_column(String(40))
    submitted_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    decided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    decided_by_id: Mapped[int | None] = mapped_column(ForeignKey("employees.id", ondelete="SET NULL"))
    version: Mapped[int] = mapped_column(Integer, default=1)
    created_at: Mapped[datetime] = _created()
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now(), onupdate=func.now())

    employee: Mapped[Employee] = relationship(foreign_keys=[employee_id])
    photos: Mapped[list["VisitPhoto"]] = relationship(
        back_populates="visit", cascade="all, delete-orphan", order_by="VisitPhoto.id"
    )
    events: Mapped[list["VisitEvent"]] = relationship(
        back_populates="visit", cascade="all, delete-orphan", order_by="VisitEvent.id.desc()"
    )


class VisitPhoto(Base):
    __tablename__ = "visit_photos"

    id: Mapped[int] = mapped_column(primary_key=True)
    visit_id: Mapped[int] = mapped_column(ForeignKey("visits.id", ondelete="CASCADE"), index=True)
    path: Mapped[str] = mapped_column(String(300))
    label: Mapped[str | None] = mapped_column(String(60))
    created_at: Mapped[datetime] = _created()

    visit: Mapped[Visit] = relationship(back_populates="photos")


class VisitEvent(Base):
    """Approval history. Rows are only ever added."""

    __tablename__ = "visit_events"

    id: Mapped[int] = mapped_column(primary_key=True)
    visit_id: Mapped[int] = mapped_column(ForeignKey("visits.id", ondelete="CASCADE"), index=True)
    actor_id: Mapped[int | None] = mapped_column(ForeignKey("employees.id", ondelete="SET NULL"))
    title: Mapped[str] = mapped_column(String(120))
    from_status: Mapped[str | None] = mapped_column(String(20))
    to_status: Mapped[str | None] = mapped_column(String(20))
    reason_code: Mapped[str | None] = mapped_column(String(40))
    note: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = _created()

    visit: Mapped[Visit] = relationship(back_populates="events")
    actor: Mapped[Employee | None] = relationship()


# ---------------------------------------------------------------- targets


class TargetAssignment(Base):
    __tablename__ = "target_assignments"
    __table_args__ = (UniqueConstraint("employee_id", "metric", "period", name="uq_target_assignment"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    employee_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"), index=True)
    # eligible_visits | sales | new_outlets | collections | attendance_days | custom
    metric: Mapped[str] = mapped_column(String(30))
    label: Mapped[str | None] = mapped_column(String(80))  # display name for custom metrics
    period: Mapped[str] = mapped_column(String(7))  # YYYY-MM
    target: Mapped[float] = mapped_column(Float)
    manual_actual: Mapped[float | None] = mapped_column(Float)  # only for custom metrics

    employee: Mapped[Employee] = relationship()


# ---------------------------------------------------------------- salary and payroll


class SalaryStructure(Base):
    __tablename__ = "salary_structures"

    id: Mapped[int] = mapped_column(primary_key=True)
    code: Mapped[str] = mapped_column(String(30), unique=True)
    name: Mapped[str] = mapped_column(String(120))
    version: Mapped[int] = mapped_column(Integer, default=1)
    effective_from: Mapped[date | None] = mapped_column(Date)
    fixed_amount: Mapped[int] = mapped_column(Integer)  # monthly, whole rupees


class SalaryComponent(Base):
    __tablename__ = "salary_components"

    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str] = mapped_column(String(120))
    kind: Mapped[str] = mapped_column(String(20))  # earning | deduction
    # base: the structure's fixed amount | fixed: this amount every month |
    # attendance_threshold: amount when attendance % >= threshold | achievement_slab: incentive rules
    calculation: Mapped[str] = mapped_column(String(30))
    amount: Mapped[int] = mapped_column(Integer, default=0)
    threshold: Mapped[float | None] = mapped_column(Float)
    enabled: Mapped[bool] = mapped_column(Boolean, default=True)


class IncentiveRule(Base):
    __tablename__ = "incentive_rules"

    id: Mapped[int] = mapped_column(primary_key=True)
    min_achievement: Mapped[float] = mapped_column(Float)
    max_achievement: Mapped[float | None] = mapped_column(Float)  # None = no upper limit
    payout: Mapped[int] = mapped_column(Integer)
    min_attendance: Mapped[float] = mapped_column(Float, default=0)


class DeductionPolicy(Base):
    __tablename__ = "deduction_policies"

    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str] = mapped_column(String(120))
    amount: Mapped[int] = mapped_column(Integer)
    mode: Mapped[str] = mapped_column(String(20))  # fixed | per_absence
    enabled: Mapped[bool] = mapped_column(Boolean, default=True)


class PayrollLine(Base):
    __tablename__ = "payroll_lines"
    __table_args__ = (UniqueConstraint("employee_id", "period", name="uq_payroll_line"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    employee_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"), index=True)
    period: Mapped[str] = mapped_column(String(7), index=True)  # YYYY-MM
    working_days: Mapped[int] = mapped_column(Integer)
    paid_days: Mapped[int] = mapped_column(Integer)
    absences: Mapped[int] = mapped_column(Integer)
    fixed: Mapped[int] = mapped_column(Integer)
    attendance_pct: Mapped[float] = mapped_column(Float)
    target_pct: Mapped[float] = mapped_column(Float)
    performance: Mapped[int] = mapped_column(Integer)
    attendance_bonus: Mapped[int] = mapped_column(Integer)
    deductions: Mapped[int] = mapped_column(Integer)
    adjustment: Mapped[int] = mapped_column(Integer, default=0)
    adjustment_note: Mapped[str | None] = mapped_column(Text)
    net: Mapped[int] = mapped_column(Integer)
    breakdown: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)
    status: Mapped[str] = mapped_column(String(20), default="calculated")  # calculated | verified | approved | paid
    held: Mapped[bool] = mapped_column(Boolean, default=False)
    hold_reason: Mapped[str | None] = mapped_column(Text)
    payment_ref: Mapped[str | None] = mapped_column(String(80))
    paid_on: Mapped[date | None] = mapped_column(Date)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now(), onupdate=func.now())

    employee: Mapped[Employee] = relationship()


class PayrollRecommendation(Base):
    """A Team Lead's monthly payroll verification for one employee."""

    __tablename__ = "payroll_recommendations"
    __table_args__ = (UniqueConstraint("employee_id", "period", name="uq_payroll_recommendation"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    employee_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"), index=True)
    period: Mapped[str] = mapped_column(String(7))
    choice: Mapped[str] = mapped_column(String(20))  # calculated | changed | hold
    remarks: Mapped[str | None] = mapped_column(String(500))
    reviewer_id: Mapped[int | None] = mapped_column(ForeignKey("employees.id", ondelete="SET NULL"))
    created_at: Mapped[datetime] = _created()

    reviewer: Mapped[Employee | None] = relationship(foreign_keys=[reviewer_id])


# ---------------------------------------------------------------- notifications and audit


class Notification(Base):
    __tablename__ = "notifications"

    id: Mapped[int] = mapped_column(primary_key=True)
    recipient_id: Mapped[int] = mapped_column(ForeignKey("employees.id", ondelete="CASCADE"), index=True)
    title: Mapped[str] = mapped_column(String(200))
    body: Mapped[str | None] = mapped_column(Text)
    record_type: Mapped[str | None] = mapped_column(String(30))
    record_id: Mapped[str | None] = mapped_column(String(40))
    read_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = _created()


class AuditLog(Base):
    __tablename__ = "audit_logs"

    id: Mapped[int] = mapped_column(primary_key=True)
    actor_id: Mapped[int | None] = mapped_column(ForeignKey("employees.id", ondelete="SET NULL"), index=True)
    action: Mapped[str] = mapped_column(String(60))
    entity: Mapped[str] = mapped_column(String(40))
    entity_id: Mapped[str | None] = mapped_column(String(40))
    detail: Mapped[dict[str, Any]] = mapped_column(JSON, default=dict)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), server_default=func.now(), index=True)

    actor: Mapped[Employee | None] = relationship()
