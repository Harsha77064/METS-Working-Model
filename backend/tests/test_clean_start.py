"""An empty database, one admin, and every other account made from the dashboard,
with the face check switched off."""

import json

import pytest

from app.core.config import settings
from app.create_admin import create_admin
from app.models import FaceCapture, SalaryComponent
from app.services.payroll import add_standard_components
from app.core.timeutil import today_local
from tests.conftest import PASSWORD, admin_login, geo, mobile_login

API = "/api/v1"


@pytest.fixture
def face_off(monkeypatch):
    monkeypatch.setattr(settings, "face_check_enabled", False)


def sign_in_without_face(client, code):
    r = client.post(f"{API}/auth/login", json={"login": code, "password": PASSWORD})
    assert r.status_code == 200 and r.json()["face_check_required"] is False
    r = client.post(f"{API}/auth/face", data={"login_token": r.json()["login_token"]})
    assert r.status_code == 200 and r.json()["matched"], r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


def test_admin_creates_everyone_and_they_work_without_selfies(client, db, face_off):
    create_admin(db, "ADMIN-1", "First Admin", "admin@test.local", PASSWORD)
    admin = admin_login(client)

    team = client.post(f"{API}/admin/teams", headers=admin, json={"name": "North"}).json()
    people = {}
    for code, role in (("TL-1", "team_lead"), ("TL-9", "team_lead"), ("EMP-1", "executive")):
        r = client.post(f"{API}/admin/employees", headers=admin, json={
            "code": code, "name": code, "role": role, "team_id": team["id"], "password": PASSWORD})
        assert r.status_code == 201, r.text
        people[code] = r.json()
    # The first Team Lead added to a team leads it; a second one does not replace them.
    assert client.get(f"{API}/admin/teams", headers=admin).json()[0]["lead"]["code"] == "TL-1"
    assert people["EMP-1"]["joined_on"] == today_local().isoformat()

    employee = sign_in_without_face(client, "EMP-1")
    me = client.get(f"{API}/me", headers=employee).json()
    assert me["team_lead"] == "TL-1" and me["joined"] and me["face_check_required"] is False
    r = client.post(f"{API}/attendance/check-in", headers=employee, data={"data": json.dumps({"geo": geo()})})
    assert r.status_code == 200, r.text
    assert client.post(f"{API}/attendance/check-out", headers=employee, json={}).status_code == 200
    assert db.query(FaceCapture).count() == 0

    lead = sign_in_without_face(client, "TL-1")
    profile = client.get(f"{API}/auth/me", headers=lead).json()
    assert profile["teams"][0]["name"] == "North" and profile["face_check_required"] is False
    r = client.post(f"{API}/attendance/check-in", headers=lead, data={"data": json.dumps({"geo": geo()})})
    assert r.status_code == 200, r.text


def test_empty_database_pages_load(client, db):
    create_admin(db, "ADMIN-1", "First Admin", "admin@test.local", PASSWORD)
    admin = admin_login(client)
    month = today_local().strftime("%Y-%m")
    for path in ("dashboard", "employees", "teams", f"attendance/summary?month={month}", "attendance/exceptions", "leave",
                 "holidays", "tracking/live", "visits", f"targets?period={month}", f"payroll/{month}", "audit-logs", "settings"):
        r = client.get(f"{API}/admin/{path}", headers=admin)
        assert r.status_code == 200, (path, r.text)


def test_face_check_still_needed_when_on(client, org):
    token = client.post(f"{API}/auth/login", json={"login": "EX-a1", "password": PASSWORD}).json()
    assert token["face_check_required"] is True
    assert client.post(f"{API}/auth/face", data={"login_token": token["login_token"]}).status_code == 422
    h = mobile_login(client, "EX-a1")
    r = client.post(f"{API}/attendance/check-in", headers=h, data={"data": json.dumps({"geo": geo()})})
    assert r.status_code == 422


@pytest.mark.parametrize("code, email, password", [
    ("admin-1", None, PASSWORD), ("ADMIN-2", "ADMIN@test.local", PASSWORD), ("ADMIN-2", None, "short"), ("no spaces", None, PASSWORD)])
def test_create_admin_refuses(db, code, email, password):
    create_admin(db, "ADMIN-1", "First Admin", "admin@test.local", PASSWORD)
    with pytest.raises(ValueError):
        create_admin(db, code, "Someone", email, password)


def test_incentives_are_paid_on_a_new_database(client, db):
    create_admin(db, "ADMIN-1", "First Admin", "admin@test.local", PASSWORD)
    admin = admin_login(client)

    def post(path, **body):
        r = client.post(f"{API}/admin/{path}", headers=admin, json=body)
        assert r.status_code in (200, 201), r.text
        return r.json()

    structure = post("salary-structures", code="FE", name="Field Executive", fixed_amount=15000)
    post("incentive-rules", min_achievement=0, max_achievement=None, payout=3000, min_attendance=0)
    emp = post("employees", code="EMP-1", name="Asha", password=PASSWORD, salary_structure_id=structure["id"])
    month = today_local().strftime("%Y-%m")
    post(f"payroll/{month}/calculate")
    line = next(x for x in client.get(f"{API}/admin/payroll/{month}", headers=admin).json()["items"]
                if x["employee"]["id"] == emp["id"])
    assert (line["fixed"], line["performance"], line["net"]) == (15000, 3000, 18000)


def test_standard_components_are_added_once(db):
    assert add_standard_components(db) == 3
    db.commit()
    assert add_standard_components(db) == 0
    assert db.query(SalaryComponent).count() == 3
