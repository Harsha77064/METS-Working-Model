from app.core.timeutil import previous_month, today_local
from tests.conftest import PASSWORD, admin_login, mobile_login


def period_now() -> str:
    t = today_local()
    return f"{t.year}-{t.month:02d}"


def test_admin_creates_team_and_employee(client, org):
    admin = admin_login(client)
    r = client.post("/api/v1/admin/teams", headers=admin, json={"name": "Pune", "lead_id": org["lead_a"]})
    assert r.status_code == 201, r.text
    team_id = r.json()["id"]
    r = client.post("/api/v1/admin/employees", headers=admin, json={
        "code": "EX-new", "name": "New Person", "email": "new@test.local", "role": "executive",
        "team_id": team_id, "password": "Welcome@123"})
    assert r.status_code == 201, r.text
    assert r.json()["team"]["name"] == "Pune"
    dup = client.post("/api/v1/admin/employees", headers=admin, json={
        "code": "EX-new", "name": "Dup", "role": "executive", "password": "Welcome@123"})
    assert dup.status_code == 409
    r = client.patch(f"/api/v1/admin/employees/{r.json()['id']}", headers=admin, json={"status": "inactive"})
    assert r.json()["status"] == "inactive"
    r = client.post("/api/v1/auth/login", json={"login": "EX-new", "password": "Welcome@123"})
    assert r.status_code == 401
    logs = client.get("/api/v1/admin/audit-logs", headers=admin).json()["items"]
    assert {"employee.create", "employee.update", "team.create"} <= {l["action"] for l in logs}


def test_team_lead_must_have_lead_role(client, org):
    admin = admin_login(client)
    r = client.post("/api/v1/admin/teams", headers=admin, json={"name": "X", "lead_id": org["a1"]})
    assert r.status_code == 422


def test_salary_config_crud(client, org):
    admin = admin_login(client)
    r = client.post("/api/v1/admin/incentive-rules", headers=admin,
                    json={"min_achievement": 50, "max_achievement": 79, "payout": 1500, "min_attendance": 0})
    assert r.status_code == 201
    rid = r.json()["id"]
    r = client.put(f"/api/v1/admin/incentive-rules/{rid}", headers=admin,
                   json={"min_achievement": 50, "max_achievement": 79, "payout": 2000, "min_attendance": 0})
    assert r.json()["payout"] == 2000
    assert len(client.get("/api/v1/admin/incentive-rules", headers=admin).json()) == 1
    assert client.delete(f"/api/v1/admin/incentive-rules/{rid}", headers=admin).status_code == 204


def test_payroll_calculate_approve_pay_and_payslip(client, org):
    admin = admin_login(client)
    for body in ({"name": "Basic", "kind": "earning", "calculation": "base"},
                 {"name": "Attendance incentive", "kind": "earning", "calculation": "attendance_threshold",
                  "amount": 1000, "threshold": 0},
                 {"name": "Performance incentive", "kind": "earning", "calculation": "achievement_slab"}):
        assert client.post("/api/v1/admin/salary-components", headers=admin, json=body).status_code == 201
    client.post("/api/v1/admin/incentive-rules", headers=admin,
                json={"min_achievement": 0, "max_achievement": None, "payout": 500, "min_attendance": 0})
    client.post("/api/v1/admin/deduction-policies", headers=admin, json={"name": "PF", "amount": 200, "mode": "fixed"})

    period = period_now()
    result = client.post(f"/api/v1/admin/payroll/{period}/calculate", headers=admin).json()
    assert result["calculated"] == 5  # 2 leads + 3 executives
    lines = client.get(f"/api/v1/admin/payroll/{period}", headers=admin).json()["items"]
    line = next(l for l in lines if l["employee"]["code"] == "EX-a1")
    assert line["fixed"] == 15000 and line["attendance_bonus"] == 1000 and line["performance"] == 500
    # base + attendance incentive + performance slab - PF (no per-absence policy configured)
    assert line["deductions"] == 200 and line["net"] == 15000 + 1000 + 500 - 200

    lid = line["id"]
    r = client.post(f"/api/v1/admin/payroll/lines/{lid}/adjust", headers=admin, json={"amount": 250, "note": "Fuel"})
    assert r.json()["net"] == line["net"] + 250 and r.json()["breakdown"]["earnings"]["Adjustment"] == 250
    assert client.post(f"/api/v1/admin/payroll/lines/{lid}/approve", headers=admin).status_code == 409  # not verified
    client.post(f"/api/v1/admin/payroll/lines/{lid}/verify", headers=admin)
    client.post(f"/api/v1/admin/payroll/lines/{lid}/hold", headers=admin, json={"reason": "Check"})
    assert client.post(f"/api/v1/admin/payroll/lines/{lid}/approve", headers=admin).status_code == 409  # held
    client.post(f"/api/v1/admin/payroll/lines/{lid}/release", headers=admin)
    assert client.post(f"/api/v1/admin/payroll/lines/{lid}/approve", headers=admin).status_code == 200
    r = client.post(f"/api/v1/admin/payroll/lines/{lid}/pay", headers=admin, json={"payment_ref": "NEFT-1"})
    assert r.json()["status"] == "paid"
    # Recalculating doesn't touch a paid line.
    again = client.post(f"/api/v1/admin/payroll/{period}/calculate", headers=admin).json()
    assert again["locked"] == 1

    ex = mobile_login(client, "EX-a1")
    slips = client.get("/api/v1/payslips", headers=ex).json()
    assert len(slips) == 1
    slip = slips[0]
    assert slip["month"] == f"{period}-01" and slip["account_ending"] == "4417"
    assert sum(slip["earnings"].values()) - sum(slip["deductions"].values()) == slip["net"]


def test_lead_payroll_recommendation(client, org):
    lead = mobile_login(client, "TL-a")
    period = previous_month(period_now())
    body = {"employee_id": org["a1"], "period": period, "choice": "hold"}
    r = client.post("/api/v1/payroll/recommendations", headers=lead, json=body)
    assert r.status_code == 422  # remarks needed
    r = client.post("/api/v1/payroll/recommendations", headers=lead, json=body | {"remarks": "Missing visits"})
    assert r.status_code == 200, r.text
    r = client.post("/api/v1/payroll/recommendations", headers=lead, json=body | {"remarks": "Again"})
    assert r.status_code == 409
    r = client.post("/api/v1/payroll/recommendations", headers=lead,
                    json={"employee_id": org["b"], "period": period, "choice": "calculated"})
    assert r.status_code == 404  # not in this lead's team
    report = client.get(f"/api/v1/reports/performance?period={period}", headers=lead).json()
    assert report["recommendations"] == {"submitted": 1, "required": 2}


def test_team_lead_dashboard_and_members(client, org):
    import json

    from tests.conftest import PHOTO, geo
    ex = mobile_login(client, "EX-a1")
    client.post("/api/v1/attendance/check-in", headers=ex, data={"data": json.dumps({"geo": geo()})},
                files={"selfie": ("s.png", PHOTO, "image/png")})
    lead = mobile_login(client, "TL-a")
    dash = client.get("/api/v1/dashboard/team-lead", headers=lead).json()
    assert dash["headcount"] == 2
    assert dash["attendance"]["late"] == 1 and dash["attendance"]["not_in"] == 1
    members = client.get(f"/api/v1/teams/{org['team_a']}/members?attendance_status=not_in", headers=lead).json()
    assert [m["code"] for m in members["items"]] == ["EX-a2"]
    detail = client.get(f"/api/v1/employees/{org['a1']}", headers=lead).json()
    assert detail["today"]["attendance_status"] == "late"
    me = client.get("/api/v1/auth/me", headers=lead).json()
    assert me["team_ids"] == [org["team_a"]] and me["teams"][0]["headcount"] == 2


def test_admin_dashboard_loads(client, org):
    admin = admin_login(client)
    r = client.get("/api/v1/admin/dashboard", headers=admin)
    assert r.status_code == 200
    assert r.json()["headcount"] == 5


def test_validation_errors_have_readable_detail(client, org):
    r = client.post("/api/v1/auth/login", json={"password": PASSWORD})
    assert r.status_code == 422
    assert isinstance(r.json()["detail"], str) and r.json()["code"] == "VALIDATION_ERROR"


def test_admin_broadcast_reaches_staff(client, org):
    admin = admin_login(client)
    r = client.post("/api/v1/admin/notifications/broadcast", headers=admin,
                    json={"title": "Team meeting at 10", "team_id": org["team_a"]})
    assert r.status_code == 201 and r.json()["sent"] == 3  # lead_a, exec_a1, exec_a2
    r = client.post("/api/v1/admin/notifications/broadcast", headers=admin, json={"title": "Holiday on Friday"})
    assert r.json()["sent"] == 5
    inbox = client.get("/api/v1/notifications", headers=mobile_login(client, "EX-b")).json()
    assert [n["title"] for n in inbox["items"]] == ["Holiday on Friday"]
    logs = client.get("/api/v1/admin/audit-logs?entity=notification", headers=admin).json()["items"]
    assert logs[0]["detail"]["title"] == "Holiday on Friday"


def test_admin_settings_are_read_only_values(client, org):
    r = client.get("/api/v1/admin/settings", headers=admin_login(client))
    assert r.status_code == 200 and r.json()["timezone"] == "Asia/Kolkata"
    assert client.get("/api/v1/admin/settings", headers=mobile_login(client, "EX-b")).status_code == 403
