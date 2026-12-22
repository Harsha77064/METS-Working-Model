"""Request bodies. Responses are built as plain dicts in serializers.py so the
field names match the apps exactly."""

from datetime import date, datetime
from typing import Literal

from pydantic import AliasChoices, BaseModel, ConfigDict, Field, field_validator


class Body(BaseModel):
    model_config = ConfigDict(extra="ignore", str_strip_whitespace=True)


class GeoIn(Body):
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    accuracy_m: float | None = Field(default=None, ge=0)
    # The Executive app sends "time"; the Team Lead handoff uses "captured_at".
    time: datetime = Field(validation_alias=AliasChoices("time", "captured_at"))
    place: str | None = Field(default=None, max_length=200)
    address: str | None = Field(default=None, max_length=300)


# ---------------------------------------------------------------- auth


class LoginIn(Body):
    # Executive app: "login"; Team Lead app: "team_lead_code"; admin: code or email.
    login: str = Field(min_length=1, max_length=200, validation_alias=AliasChoices("login", "team_lead_code", "email"))
    password: str = Field(max_length=72)


class RefreshIn(Body):
    refresh_token: str


class ChangePasswordIn(Body):
    current_password: str = Field(max_length=72)
    new_password: str = Field(min_length=8, max_length=72)


# ---------------------------------------------------------------- attendance


class CheckInData(Body):
    geo: GeoIn


class CheckOutData(Body):
    geo: GeoIn | None = None
    shift_id: int | None = None


class LeaveIn(Body):
    start_date: date
    end_date: date
    leave_type: Literal["casual", "sick", "earned", "other"] = "casual"
    reason: str | None = Field(default=None, max_length=1000)


class ExceptionIn(Body):
    kind: Literal["face", "correction"]
    work_date: date
    detail: str = Field(min_length=3, max_length=1000)


class TrackingPoint(Body):
    client_event_id: str = Field(min_length=1, max_length=64)
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)
    accuracy_m: float | None = Field(default=None, ge=0)
    captured_at: datetime


class TrackingIn(Body):
    points: list[TrackingPoint] = Field(min_length=1, max_length=500)


# ---------------------------------------------------------------- visits


class VisitIn(Body):
    outlet_name: str = Field(min_length=1, max_length=200)
    outlet_type: str | None = Field(default=None, max_length=60)
    area: str | None = Field(default=None, max_length=120)
    purpose: str = Field(min_length=1, max_length=40)
    contact_person: str | None = Field(default=None, max_length=120)
    notes: str | None = Field(default=None, max_length=2000)
    order_value: int | None = Field(default=None, ge=0)
    geo: GeoIn | None = None
    submit: bool = False
    keep_photos: list[str] = Field(default_factory=list)
    client_visit_id: str | None = Field(default=None, max_length=64)


ReviewAction = Literal["approve", "request-correction", "reject", "escalate"]


class ReviewIn(Body):
    expected_version: int | None = None
    reason_code: str | None = Field(default=None, max_length=40)
    notes: str | None = Field(default=None, max_length=1000)


# ---------------------------------------------------------------- payroll recommendation


class RecommendationIn(Body):
    employee_id: int
    period: str = Field(pattern=r"^\d{4}-\d{2}$")
    choice: Literal["calculated", "changed", "hold"]
    remarks: str | None = Field(default=None, max_length=500)

    @field_validator("remarks")
    @classmethod
    def _blank_to_none(cls, v: str | None) -> str | None:
        return v or None


# ---------------------------------------------------------------- admin


Role = Literal["admin", "team_lead", "executive"]


class EmployeeCreate(Body):
    code: str = Field(min_length=2, max_length=30, pattern=r"^[A-Za-z0-9-]+$")
    name: str = Field(min_length=1, max_length=120)
    email: str | None = Field(default=None, max_length=200)
    phone: str | None = Field(default=None, max_length=30)
    alternate_phone: str | None = Field(default=None, max_length=30)
    blood_group: str | None = Field(default=None, max_length=5)
    role: Role = "executive"
    team_id: int | None = None
    territory: str | None = Field(default=None, max_length=120)
    joined_on: date | None = None
    password: str = Field(min_length=8, max_length=72)
    bank_account_last4: str | None = Field(default=None, pattern=r"^\d{4}$")
    salary_structure_id: int | None = None


class EmployeeUpdate(Body):
    name: str | None = Field(default=None, min_length=1, max_length=120)
    email: str | None = Field(default=None, max_length=200)
    phone: str | None = Field(default=None, max_length=30)
    alternate_phone: str | None = Field(default=None, max_length=30)
    blood_group: str | None = Field(default=None, max_length=5)
    role: Role | None = None
    team_id: int | None = None
    territory: str | None = Field(default=None, max_length=120)
    joined_on: date | None = None
    status: Literal["active", "inactive"] | None = None
    bank_account_last4: str | None = Field(default=None, pattern=r"^\d{4}$")
    salary_structure_id: int | None = None


class PasswordResetIn(Body):
    new_password: str = Field(min_length=8, max_length=72)


_HHMM = r"^([01]\d|2[0-3]):[0-5]\d$"


class TeamCreate(Body):
    name: str = Field(min_length=1, max_length=120)
    lead_id: int | None = None
    territories: str = Field(default="", max_length=2000)
    shift_start: str = Field(default="09:30", pattern=_HHMM)
    shift_end: str = Field(default="18:30", pattern=_HHMM)
    work_days: str = Field(default="1,2,3,4,5,6", pattern=r"^[1-7](,[1-7])*$")
    daily_visit_target: int = Field(default=6, ge=0, le=100)


class TeamUpdate(Body):
    name: str | None = Field(default=None, min_length=1, max_length=120)
    lead_id: int | None = None
    territories: str | None = Field(default=None, max_length=2000)
    shift_start: str | None = Field(default=None, pattern=_HHMM)
    shift_end: str | None = Field(default=None, pattern=_HHMM)
    work_days: str | None = Field(default=None, pattern=r"^[1-7](,[1-7])*$")
    daily_visit_target: int | None = Field(default=None, ge=0, le=100)
    status: Literal["active", "inactive"] | None = None


class DecisionIn(Body):
    note: str | None = Field(default=None, max_length=1000)


class HolidayIn(Body):
    name: str = Field(min_length=1, max_length=120)
    date: date
    type: str = Field(default="Public", max_length=30)


Metric = Literal["eligible_visits", "sales", "new_outlets", "collections", "attendance_days", "custom"]


class TargetIn(Body):
    employee_id: int
    metric: Metric
    label: str | None = Field(default=None, max_length=80)
    period: str = Field(pattern=r"^\d{4}-\d{2}$")
    target: float = Field(gt=0)
    manual_actual: float | None = Field(default=None, ge=0)


class TargetUpdate(Body):
    target: float | None = Field(default=None, gt=0)
    label: str | None = Field(default=None, max_length=80)
    manual_actual: float | None = Field(default=None, ge=0)


class SalaryStructureIn(Body):
    code: str = Field(min_length=1, max_length=30)
    name: str = Field(min_length=1, max_length=120)
    version: int = Field(default=1, ge=1)
    effective_from: date | None = None
    fixed_amount: int = Field(ge=0)


class SalaryComponentIn(Body):
    name: str = Field(min_length=1, max_length=120)
    kind: Literal["earning", "deduction"]
    calculation: Literal["base", "fixed", "attendance_threshold", "achievement_slab"]
    amount: int = Field(default=0, ge=0)
    threshold: float | None = Field(default=None, ge=0, le=100)
    enabled: bool = True


class IncentiveRuleIn(Body):
    min_achievement: float = Field(ge=0)
    max_achievement: float | None = Field(default=None, ge=0)
    payout: int = Field(ge=0)
    min_attendance: float = Field(default=0, ge=0, le=100)


class DeductionPolicyIn(Body):
    name: str = Field(min_length=1, max_length=120)
    amount: int = Field(ge=0)
    mode: Literal["fixed", "per_absence"]
    enabled: bool = True


class PayrollHoldIn(Body):
    reason: str = Field(min_length=1, max_length=1000)


class PayrollAdjustIn(Body):
    amount: int
    note: str = Field(min_length=1, max_length=1000)


class PayrollPayIn(Body):
    payment_ref: str = Field(min_length=1, max_length=80)
    paid_on: date | None = None


class BroadcastIn(Body):
    title: str = Field(min_length=1, max_length=200)
    body: str | None = Field(default=None, max_length=2000)
    team_id: int | None = None  # None sends to every active employee
