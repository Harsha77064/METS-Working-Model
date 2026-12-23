"""Tests run against a real PostgreSQL database named by TEST_DATABASE_URL.
Every table is emptied before each test."""

import json
import os
import tempfile
from datetime import UTC, date, datetime

import pytest

TEST_DB = os.environ.get("TEST_DATABASE_URL", "postgresql+psycopg://postgres@127.0.0.1:55432/mets_test")
os.environ["DATABASE_URL"] = TEST_DB
os.environ["FACE_CHECK_ENABLED"] = "true"  # whatever this machine's .env says
os.environ.setdefault("UPLOAD_DIR", tempfile.mkdtemp(prefix="mets-test-uploads-"))

from fastapi.testclient import TestClient  # noqa: E402
from sqlalchemy import text  # noqa: E402

from app.core.db import Base, SessionLocal, engine  # noqa: E402
from app.main import app  # noqa: E402
from app.models import Employee, SalaryStructure, Team  # noqa: E402
from app.core.security import hash_password  # noqa: E402
from app.seed import png  # noqa: E402

PASSWORD = "Test@12345"
PHOTO = png((200, 100, 50), 8)


@pytest.fixture(scope="session", autouse=True)
def schema():
    Base.metadata.drop_all(engine)
    Base.metadata.create_all(engine)
    yield


@pytest.fixture(autouse=True)
def clean():
    with engine.begin() as conn:
        conn.execute(text("TRUNCATE " + ", ".join(t.name for t in Base.metadata.sorted_tables) + " RESTART IDENTITY CASCADE"))
    yield


@pytest.fixture
def db():
    with SessionLocal() as session:
        yield session


@pytest.fixture
def client():
    return TestClient(app)


@pytest.fixture
def org(db):
    """Two teams. Team A: lead_a, exec_a1, exec_a2. Team B: lead_b, exec_b. Plus an admin."""
    pw = hash_password(PASSWORD)
    structure = SalaryStructure(code="FE", name="Field Exec", fixed_amount=15000)
    db.add(structure)
    db.flush()
    people = {}
    admin = Employee(code="ADM-1", name="Admin", email="admin@test.local", role="admin", password_hash=pw)
    db.add(admin)
    people["admin"] = admin
    for key in ("a", "b"):
        team = Team(name=f"Team {key.upper()}", shift_start="00:00", work_days="1,2,3,4,5,6,7")
        db.add(team)
        db.flush()
        lead = Employee(code=f"TL-{key}", name=f"Lead {key}", role="team_lead", team_id=team.id, password_hash=pw,
                        joined_on=date(2025, 1, 1), salary_structure_id=structure.id)
        db.add(lead)
        db.flush()
        team.lead_id = lead.id
        people[f"team_{key}"] = team
        people[f"lead_{key}"] = lead
    for code, team_key in (("EX-a1", "a"), ("EX-a2", "a"), ("EX-b", "b")):
        e = Employee(code=code, name=f"Exec {code}", role="executive", team_id=people[f"team_{team_key}"].id,
                     password_hash=pw, joined_on=date(2025, 1, 1), phone="+91 98765 43210",
                     bank_account_last4="4417", salary_structure_id=structure.id)
        db.add(e)
        people[code.split("-")[1]] = e
    db.commit()
    return {k: v.id if isinstance(v, (Employee, Team)) else v for k, v in people.items()}


def mobile_login(client: TestClient, code: str) -> dict:
    r = client.post("/api/v1/auth/login", json={"login": code, "password": PASSWORD})
    assert r.status_code == 200, r.text
    r = client.post("/api/v1/auth/face", data={"login_token": r.json()["login_token"]},
                    files={"selfie": ("selfie.png", PHOTO, "image/png")})
    assert r.status_code == 200 and r.json()["matched"], r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


def admin_login(client: TestClient) -> dict:
    r = client.post("/api/v1/auth/admin/login", json={"login": "admin@test.local", "password": PASSWORD})
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


def geo(**over) -> dict:
    g = {"latitude": 17.49, "longitude": 78.39, "accuracy_m": 8,
         "time": datetime.now(UTC).isoformat().replace("+00:00", "Z"), "place": "KPHB"}
    return g | over


def save_visit(client, headers, submit=True, photos=1, ref=None, **fields):
    data = {"outlet_name": "Sri Sai Traders", "outlet_type": "Retailer", "purpose": "Order booking",
            "order_value": 12500, "geo": geo(), "submit": submit} | fields
    files = [("photos", (f"p{i}.png", PHOTO, "image/png")) for i in range(photos)]
    method = client.put if ref else client.post
    path = f"/api/v1/visits/{ref}" if ref else "/api/v1/visits"
    return method(path, headers=headers, data={"data": json.dumps(data)}, files=files or None)
