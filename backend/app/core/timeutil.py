import calendar
import re
from datetime import UTC, date, datetime, time, timedelta
from zoneinfo import ZoneInfo

from app.core.config import settings
from app.core.errors import ApiError

TZ = ZoneInfo(settings.timezone)


def now_utc() -> datetime:
    return datetime.now(UTC)


def today_local() -> date:
    return now_utc().astimezone(TZ).date()


def local_date(dt: datetime) -> date:
    return dt.astimezone(TZ).date()


def local_time(dt: datetime) -> time:
    return dt.astimezone(TZ).time()


def iso(dt: datetime | None) -> str | None:
    """UTC timestamp with a Z, as the apps expect: 2026-12-03T03:52:00Z."""
    if dt is None:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=UTC)
    return dt.astimezone(UTC).isoformat(timespec="seconds").replace("+00:00", "Z")


def as_utc(dt: datetime) -> datetime:
    return dt.replace(tzinfo=UTC) if dt.tzinfo is None else dt.astimezone(UTC)


def local_day_bounds(start: date, end: date) -> tuple[datetime, datetime]:
    """UTC instants covering local dates start..end inclusive."""
    lo = datetime.combine(start, time.min, TZ).astimezone(UTC)
    hi = datetime.combine(end + timedelta(days=1), time.min, TZ).astimezone(UTC)
    return lo, hi


_MONTH = re.compile(r"^(\d{4})-(\d{2})$")


def parse_month(value: str | None) -> tuple[str, date, date]:
    """'2026-12' -> ('2026-12', first day, last day). None = current month."""
    if not value:
        t = today_local()
        value = f"{t.year}-{t.month:02d}"
    m = _MONTH.match(value)
    if not m or not 1 <= int(m.group(2)) <= 12:
        raise ApiError(422, "VALIDATION_ERROR", "Month must look like 2026-12.")
    year, month = int(m.group(1)), int(m.group(2))
    return value, date(year, month, 1), date(year, month, calendar.monthrange(year, month)[1])


def previous_month(period: str) -> str:
    _, first, _ = parse_month(period)
    prev = first - timedelta(days=1)
    return f"{prev.year}-{prev.month:02d}"


def parse_hhmm(value: str) -> time:
    h, m = value.split(":")
    return time(int(h), int(m))


def daterange(start: date, end: date):
    d = start
    while d <= end:
        yield d
        d += timedelta(days=1)
