import json
from datetime import UTC, datetime, timedelta

from tests.conftest import PHOTO, geo, mobile_login


def check_in(client, headers, **geo_over):
    return client.post("/api/v1/attendance/check-in", headers=headers,
                       data={"data": json.dumps({"geo": geo(**geo_over)})},
                       files={"selfie": ("s.png", PHOTO, "image/png")})


def test_check_in_today_and_check_out(client, org):
    h = mobile_login(client, "EX-a1")
    assert client.get("/api/v1/attendance/today", headers=h).json() is None
    r = check_in(client, h)
    assert r.status_code == 200, r.text
    day = r.json()
    assert day["status"] == "late"  # the test team's shift starts at 00:00
    assert day["check_in"].endswith("Z") and day["check_out"] is None
    assert day["geo"]["place"] == "KPHB"
    assert client.get("/api/v1/attendance/today", headers=h).json()["status"] == "late"
    assert client.get("/api/v1/attendance/active", headers=h).json()["shift"]["status"] == "open"

    r = client.post("/api/v1/attendance/check-out", headers=h, json={})
    assert r.status_code == 200, r.text
    assert r.json()["check_out"] is not None
    month = client.get("/api/v1/attendance", headers=h).json()
    assert month["totals"]["late"] == 1
    assert month["days"][0]["check_out"] is not None


def test_double_check_in_rejected(client, org):
    h = mobile_login(client, "EX-a1")
    assert check_in(client, h).status_code == 200
    r = check_in(client, h)
    assert r.status_code == 409 and r.json()["code"] == "ACTIVE_SHIFT_EXISTS"
    client.post("/api/v1/attendance/check-out", headers=h, json={})
    r = check_in(client, h)
    assert r.status_code == 409 and r.json()["code"] == "ALREADY_CHECKED_IN"


def test_check_out_without_shift(client, org):
    h = mobile_login(client, "EX-a1")
    r = client.post("/api/v1/attendance/check-out", headers=h, json={})
    assert r.status_code == 409 and r.json()["code"] == "NO_ACTIVE_SHIFT"


def test_stale_and_inaccurate_gps_rejected(client, org):
    h = mobile_login(client, "EX-a1")
    old = (datetime.now(UTC) - timedelta(minutes=10)).isoformat()
    r = check_in(client, h, time=old)
    assert r.status_code == 422 and r.json()["code"] == "LOCATION_STALE"
    r = check_in(client, h, accuracy_m=500)
    assert r.status_code == 422 and r.json()["code"] == "LOCATION_INACCURATE"


def test_team_lead_check_out_with_face(client, org):
    h = mobile_login(client, "TL-a")
    assert check_in(client, h).status_code == 200
    r = client.post("/api/v1/attendance/check-out/face", headers=h, data={"data": json.dumps({"geo": geo()})},
                    files={"selfie": ("s.png", PHOTO, "image/png")})
    assert r.status_code == 200, r.text
    assert r.json()["shift"]["status"] != "open"


def test_tracking_dedupes_and_live_map_respects_scope(client, org):
    h = mobile_login(client, "EX-a1")
    r = client.post("/api/v1/tracking/location", headers=h, json={"points": [
        {"client_event_id": "p1", "latitude": 17.5, "longitude": 78.4, "accuracy_m": 5,
         "captured_at": datetime.now(UTC).isoformat()}]})
    assert r.status_code == 409  # not checked in
    check_in(client, h)
    point = {"client_event_id": "p1", "latitude": 17.5, "longitude": 78.4, "accuracy_m": 5,
             "captured_at": datetime.now(UTC).isoformat()}
    r = client.post("/api/v1/tracking/location", headers=h, json={"points": [point]})
    assert r.json()["accepted"] == ["p1"]
    r = client.post("/api/v1/tracking/location", headers=h, json={"points": [point]})
    assert r.json()["duplicate"] == ["p1"]

    lead = mobile_login(client, "TL-a")
    live = client.get("/api/v1/tracking/live", headers=lead).json()
    marker = next(i for i in live["items"] if i["employee"]["code"] == "EX-a1")
    assert marker["location"]["latitude"] == 17.5 and marker["location"]["freshness"] == "live"
    off = next(i for i in live["items"] if i["employee"]["code"] == "EX-a2")
    assert off["location"] is None

    other = mobile_login(client, "TL-b")
    assert client.get(f"/api/v1/tracking/live?team_id={org['team_a']}", headers=other).status_code == 404
    # After check-out the position is hidden.
    client.post("/api/v1/attendance/check-out", headers=h, json={})
    live = client.get("/api/v1/tracking/live", headers=lead).json()
    assert next(i for i in live["items"] if i["employee"]["code"] == "EX-a1")["location"] is None


def test_leave_request_and_admin_approval(client, org):
    from tests.conftest import admin_login
    h = mobile_login(client, "EX-a1")
    r = client.post("/api/v1/leave", headers=h, json={"start_date": "2030-01-02", "end_date": "2030-01-03",
                                                      "leave_type": "sick"})
    assert r.status_code == 200
    admin = admin_login(client)
    pending = client.get("/api/v1/admin/leave", headers=admin).json()
    assert pending[0]["days"] == 2
    r = client.post(f"/api/v1/admin/leave/{pending[0]['id']}/approve", headers=admin, json={"note": "ok"})
    assert r.json()["status"] == "approved"
    assert client.post(f"/api/v1/admin/leave/{pending[0]['id']}/reject", headers=admin, json={}).status_code == 409
    assert client.get("/api/v1/leave", headers=h).json()[0]["status"] == "approved"
