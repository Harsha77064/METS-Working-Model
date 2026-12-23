"""Fill the database with demo data matching the three frontends.

    python -m app.seed           # only into an empty database
    python -m app.seed --reset   # wipe every table first

Demo logins (test values only, change them before real use):
    Admin dashboard  admin@mets.local / Admin@12345
    Team Lead app    TL-2041 / Demo@1234
    Executive app    BDE-10427 / Demo@1234
"""

import argparse
import random
import struct
import sys
import zlib
from datetime import date, datetime, time, timedelta

from sqlalchemy import select, text

from app.core.db import Base, SessionLocal
from app.models import AttendanceException, DeductionPolicy, Employee, Holiday, IncentiveRule, LeaveRequest, \
    PayrollLine, PayrollRecommendation, SalaryComponent, SalaryStructure, Shift, TargetAssignment, Team, Visit, VisitEvent, \
    VisitPhoto
from app.core.security import hash_password
from app.services import payroll
from app.services.storage import save_image
from app.core.timeutil import TZ, daterange, today_local

ADMIN_PASSWORD = "Admin@12345"
DEMO_PASSWORD = "Demo@1234"

TEAMS = [
    # name, lead (code, name, phone), area centre, territories, members
    ("Hyderabad West", ("TL-2041", "Priya Sharma", "+91 98480 22041"), (17.4933, 78.3996),
     "Kukatpally, KPHB, Miyapur, Madhapur",
     [("BDE-10427", "Ravi Kumar", "+91 98765 43210"), ("EMP-1001", "Anita Sharma", "+91 99001 11001"),
      ("EMP-1057", "Vikram Rao", "+91 99001 11057")]),
    ("Chennai North", ("TL-2050", "Ramesh Kumar", "+91 98400 22050"), (13.1143, 80.2329),
     "Perambur, Kolathur, Madhavaram", [("EMP-1090", "Meera Nair", "+91 99001 11090"),
                                         ("EMP-0988", "Sunil Das", "+91 99001 10988")]),
    ("Bengaluru East", ("TL-2063", "Sanjay Iyer", "+91 98450 22063"), (12.9698, 77.7500),
     "Whitefield, KR Puram, Marathahalli", [("EMP-1120", "Neha Shah", "+91 99001 11120")]),
]
OUTLETS = ["Sri Sai Traders", "Lakshmi Agencies", "Balaji Stores", "Ganesh General Store", "Sree Durga Distributors",
           "Annapurna Supermarket", "Venkateshwara Wholesale", "Krishna Medicals", "New Star Traders", "Royal Mart"]
OUTLET_TYPES = ["Retailer", "Distributor", "Wholesaler"]
PURPOSES = ["order_booking", "order_booking", "follow_up", "collections", "new_outlet"]


def png(rgb: tuple[int, int, int], size: int = 64) -> bytes:
    """A plain coloured PNG, used as a stand-in photo."""
    row = b"\x00" + bytes(rgb) * size
    raw = row * size

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def at(day: date, hh: int, mm: int) -> datetime:
    return datetime.combine(day, time(hh, mm), TZ)


def wipe(db) -> None:
    names = ", ".join(t.name for t in Base.metadata.sorted_tables)
    db.execute(text(f"TRUNCATE {names} RESTART IDENTITY CASCADE"))
    db.commit()


def seed(db) -> None:
    rnd = random.Random(42)
    today = today_local()
    this_month = today.replace(day=1)
    last_month = (this_month - timedelta(days=1)).replace(day=1)
    periods = [f"{d.year}-{d.month:02d}" for d in (last_month, this_month)]

    # ---- salary setup (values from the admin dashboard prototype)
    fe = SalaryStructure(code="SAL-FE-L1", name="Field Executive L1", version=3, effective_from=date(2026, 10, 1), fixed_amount=15000)
    tl = SalaryStructure(code="SAL-TL-L1", name="Team Lead L1", version=2, effective_from=date(2026, 10, 1), fixed_amount=22000)
    db.add_all([fe, tl,
                SalaryComponent(name="Basic / fixed earnings", kind="earning", calculation="base"),
                SalaryComponent(name="Attendance incentive", kind="earning", calculation="attendance_threshold", amount=1000, threshold=90),
                SalaryComponent(name="Performance incentive", kind="earning", calculation="achievement_slab"),
                IncentiveRule(min_achievement=50, max_achievement=79, payout=1500, min_attendance=85),
                IncentiveRule(min_achievement=80, max_achievement=99, payout=3000, min_attendance=90),
                IncentiveRule(min_achievement=100, max_achievement=None, payout=4500, min_attendance=90),
                DeductionPolicy(name="Approved monthly deduction", amount=500, mode="fixed"),
                DeductionPolicy(name="Unexcused absence deduction", amount=300, mode="per_absence")])
    for y in (today.year - 1, today.year):
        for m, d, name in ((1, 1, "New Year"), (1, 26, "Republic Day"), (8, 15, "Independence Day"),
                           (10, 2, "Gandhi Jayanti"), (12, 25, "Christmas")):
            db.add(Holiday(name=name, date=date(y, m, d), type="Public"))
    db.flush()

    admin = Employee(code="ADM-001", name="Asha Menon", email="admin@mets.local", phone="+91 90000 00001",
                     role="admin", password_hash=hash_password(ADMIN_PASSWORD), joined_on=date(2024, 6, 1))
    db.add(admin)
    demo_hash = hash_password(DEMO_PASSWORD)

    field_staff: list[tuple[Employee, tuple[float, float]]] = []
    for i, (team_name, (lcode, lname, lphone), centre, territories, people) in enumerate(TEAMS):
        team = Team(name=team_name, territories=territories)
        db.add(team)
        db.flush()
        lead = Employee(code=lcode, name=lname, email=f"{lcode.lower()}@mets.local", phone=lphone, role="team_lead",
                        team_id=team.id, territory=team_name, joined_on=date(2024, 9, 2), password_hash=demo_hash,
                        bank_account_last4=f"{3300 + i:04d}", salary_structure_id=tl.id)
        db.add(lead)
        db.flush()
        team.lead_id = lead.id
        field_staff.append((lead, centre))
        for j, (code, name, phone) in enumerate(people):
            e = Employee(code=code, name=name, email=f"{code.lower()}@mets.local", phone=phone, role="executive",
                         team_id=team.id, territory=territories.split(", ")[j % 3], joined_on=date(2025, 3, 12),
                         password_hash=demo_hash, bank_account_last4=f"{4417 + j + 10 * i:04d}",
                         salary_structure_id=fe.id, blood_group=["O+", "B+", "A+"][j % 3])
            db.add(e)
            field_staff.append((e, centre))
    db.flush()

    shared_photo = save_image(png((180, 200, 220)), ".png", "seed")
    holidays = set(db.scalars(select(Holiday.date)))

    def jitter(c: tuple[float, float]) -> tuple[float, float]:
        return c[0] + rnd.uniform(-0.02, 0.02), c[1] + rnd.uniform(-0.02, 0.02)

    def add_visit(e: Employee, centre, day: date, status: str, outlet: str | None = None, photo: str | None = None,
                  flags: list[str] | None = None, comment: str | None = None, reason: str | None = None,
                  reviewer: Employee | None = None) -> Visit:
        hh, mm = rnd.randint(10, 17), rnd.choice([0, 15, 30, 45])
        created = at(day, hh, mm)
        lat, lon = jitter(centre)
        purpose = rnd.choice(PURPOSES)
        v = Visit(employee_id=e.id, outlet_name=outlet or rnd.choice(OUTLETS), outlet_type=rnd.choice(OUTLET_TYPES),
                  area=e.territory, purpose=purpose, contact_person=rnd.choice(["Mr. Srinivas", "Mrs. Lakshmi", "Mr. Rao", "Mr. Khan"]),
                  notes="Demo visit.", order_value=rnd.choice([0, 5000, 8500, 12500, 18000, 25000]) if purpose == "order_booking" else None,
                  latitude=lat, longitude=lon, accuracy_m=rnd.choice([6, 8, 12, 15]) if not flags else 180,
                  geo_time=created, place=e.territory, address=f"{e.territory}, {e.team.name}", status=status,
                  flags=flags or [], reviewer_comment=comment, last_reason_code=reason,
                  submitted_at=None if status == "draft" else created + timedelta(minutes=5),
                  created_at=created, updated_at=created)
        db.add(v)
        db.flush()
        v.code = f"FV-{2000 + v.id}"
        db.add(VisitPhoto(visit_id=v.id, path=photo or shared_photo, label="Shop front"))
        if status == "draft":
            db.add(VisitEvent(visit_id=v.id, actor_id=e.id, title="Saved as draft", to_status="draft", created_at=created))
        else:
            db.add(VisitEvent(visit_id=v.id, actor_id=e.id, title="Submitted for approval", from_status="draft",
                              to_status="pending", created_at=created + timedelta(minutes=5)))
        if status in ("approved", "rejected", "correction", "escalated"):
            title = {"approved": "Approved", "rejected": "Rejected", "correction": "Correction requested",
                     "escalated": "Escalated to Admin"}[status]
            decided = created + timedelta(hours=3)
            v.decided_at, v.decided_by_id = decided, reviewer.id if reviewer else None
            db.add(VisitEvent(visit_id=v.id, actor_id=reviewer.id if reviewer else None, title=title, from_status="pending",
                              to_status=status, reason_code=reason, note=comment, created_at=decided))
        return v

    # ---- attendance and visits from the start of last month to yesterday
    leads = {t.id: t.lead_id for t in db.scalars(select(Team))}
    for e, centre in field_staff:
        reviewer = admin if e.role == "team_lead" else db.get(Employee, leads[e.team_id])
        for day in daterange(last_month, today - timedelta(days=1)):
            if day.isoweekday() == 7 or day in holidays:
                continue
            roll = rnd.random()
            if roll < 0.06:
                continue  # absent
            late = roll > 0.88
            cin = at(day, 9, rnd.randint(31, 55) if late else rnd.randint(5, 29))
            cout = at(day, 18, rnd.randint(30, 59))
            lat, lon = jitter(centre)
            db.add(Shift(employee_id=e.id, work_date=day, status="late" if late else "present", check_in_at=cin,
                         check_in_lat=lat, check_in_lon=lon, check_in_accuracy_m=8, check_in_place=e.territory,
                         check_out_at=cout, check_out_lat=lat, check_out_lon=lon, check_out_accuracy_m=10,
                         worked_seconds=int((cout - cin).total_seconds())))
            for _ in range(rnd.randint(1, 3)):
                status = "approved" if rnd.random() < 0.9 else "rejected"
                add_visit(e, centre, day, status, reviewer=reviewer,
                          comment="Outlet outside the assigned area." if status == "rejected" else None,
                          reason="outside_assigned_area" if status == "rejected" else None)

    # ---- open items for the review screens
    by_code = {e.code: (e, c) for e, c in field_staff}
    priya = by_code["TL-2041"][0]
    ravi, ravi_c = by_code["BDE-10427"]
    yesterday = today - timedelta(days=1)
    add_visit(ravi, ravi_c, yesterday, "correction", outlet="Sri Sai Traders",
              photo=save_image(png((210, 160, 120)), ".png", f"visits/{ravi.id}"),
              comment="Please add a shop-front photo.", reason="photo_missing", reviewer=priya)
    add_visit(ravi, ravi_c, today, "draft", outlet="Balaji Stores",
              photo=save_image(png((120, 170, 210)), ".png", f"visits/{ravi.id}"))
    for code, outlet, flagged in (("BDE-10427", "Lakshmi Agencies", False), ("EMP-1001", "Annapurna Supermarket", False),
                                  ("EMP-1057", "Royal Mart", True), ("EMP-1001", "Krishna Medicals", False),
                                  ("EMP-1057", "New Star Traders", False), ("EMP-1090", "Ganesh General Store", True)):
        e, c = by_code[code]
        add_visit(e, c, today if not flagged else yesterday, "pending", outlet=outlet,
                  flags=["low_gps_accuracy"] if flagged else None)
    sunil, sunil_c = by_code["EMP-0988"]
    add_visit(sunil, sunil_c, yesterday, "escalated", outlet="Sree Durga Distributors", flags=["low_gps_accuracy"],
              comment="Location doesn't match the outlet.", reason="location_mismatch", reviewer=by_code["TL-2050"][0])

    # ---- leave and attendance requests
    meera = by_code["EMP-1090"][0]
    neha = by_code["EMP-1120"][0]
    vikram = by_code["EMP-1057"][0]
    db.add_all([
        LeaveRequest(employee_id=meera.id, start_date=today + timedelta(days=1), end_date=today + timedelta(days=2),
                     leave_type="casual", reason="Family function"),
        LeaveRequest(employee_id=neha.id, start_date=today + timedelta(days=5), end_date=today + timedelta(days=5),
                     leave_type="sick", reason="Medical appointment"),
        AttendanceException(employee_id=meera.id, kind="face", work_date=yesterday,
                            detail="Camera verification failed after three attempts"),
        AttendanceException(employee_id=sunil.id, kind="face", work_date=yesterday, detail="Biometric service outage"),
        AttendanceException(employee_id=vikram.id, kind="correction", work_date=yesterday,
                            detail="Check-out time correction requested"),
        AttendanceException(employee_id=neha.id, kind="correction", work_date=yesterday,
                            detail="Half-day attendance correction"),
    ])

    # ---- targets for last month and this month
    for e, _ in field_staff:
        for period in periods:
            if e.role == "executive":
                db.add_all([
                    TargetAssignment(employee_id=e.id, metric="eligible_visits", period=period, target=45),
                    TargetAssignment(employee_id=e.id, metric="sales", period=period, target=300000),
                    TargetAssignment(employee_id=e.id, metric="new_outlets", period=period, target=6),
                    TargetAssignment(employee_id=e.id, metric="attendance_days", period=period, target=24),
                ])
            else:
                db.add(TargetAssignment(employee_id=e.id, metric="eligible_visits", period=period, target=30))
    db.commit()

    # ---- last month's payroll: calculated, verified by leads, approved and paid
    payroll.calculate_period(db, periods[0])
    for line in db.scalars(select(PayrollLine).where(PayrollLine.period == periods[0])):
        line.status, line.payment_ref, line.paid_on = "paid", f"NEFT-{line.id:05d}", this_month
    for e, _ in field_staff:
        if e.role == "executive" and e.code != "EMP-1057":
            db.add(PayrollRecommendation(employee_id=e.id, period=periods[0], choice="calculated",
                                         reviewer_id=leads[e.team_id]))
    db.commit()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--reset", action="store_true", help="delete all existing data first")
    args = parser.parse_args()
    with SessionLocal() as db:
        if args.reset:
            wipe(db)
        elif db.scalar(select(Employee.id).limit(1)) is not None:
            sys.exit("The database already has data. Run with --reset to replace it.")
        seed(db)
        counts = {name: db.scalar(text(f"SELECT count(*) FROM {name}"))
                  for name in ("employees", "teams", "shifts", "visits", "payroll_lines")}
    print("Demo data loaded:", ", ".join(f"{v} {k}" for k, v in counts.items()))
    print(f"Admin dashboard: admin@mets.local / {ADMIN_PASSWORD}")
    print(f"Team Lead app:   TL-2041 / {DEMO_PASSWORD}")
    print(f"Executive app:   BDE-10427 / {DEMO_PASSWORD}")


if __name__ == "__main__":
    main()
