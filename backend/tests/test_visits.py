from datetime import UTC, datetime, timedelta

from tests.conftest import admin_login, geo, mobile_login, save_visit


def test_draft_then_submit_requires_photo_and_gps(client, org):
    h = mobile_login(client, "EX-a1")
    r = save_visit(client, h, submit=False, photos=0, geo=None)
    assert r.status_code == 200, r.text
    v = r.json()
    assert v["status"] == "draft" and v["id"].startswith("FV-")
    r = save_visit(client, h, submit=True, photos=0, ref=v["id"], geo=None)
    assert r.status_code == 422 and r.json()["code"] == "LOCATION_REQUIRED"
    r = save_visit(client, h, submit=True, photos=0, ref=v["id"])
    assert r.status_code == 422 and r.json()["code"] == "PHOTO_REQUIRED"
    r = save_visit(client, h, submit=True, photos=1, ref=v["id"])
    assert r.status_code == 200
    assert r.json()["status"] == "pending"
    assert r.json()["history"][0]["title"] == "Submitted for approval"


def test_full_review_cycle_and_target_counts_once(client, org, db):
    from app.models import TargetAssignment
    from app.core.timeutil import today_local
    t = today_local()
    period = f"{t.year}-{t.month:02d}"
    db.add(TargetAssignment(employee_id=org["a1"], metric="eligible_visits", period=period, target=10))
    db.add(TargetAssignment(employee_id=org["a1"], metric="sales", period=period, target=100000))
    db.commit()

    ex = mobile_login(client, "EX-a1")
    lead = mobile_login(client, "TL-a")
    v = save_visit(client, ex).json()
    assert v["purpose"] == "Order booking" and v["purpose_code"] == "order_booking"

    pending = client.get("/api/v1/approvals/pending", headers=lead).json()
    assert pending["count"] == 1
    item = pending["items"][0]
    assert item["allowed_actions"] == ["approve", "request-correction", "reject", "escalate"]

    r = client.post(f"/api/v1/approvals/{v['id']}/request-correction", headers=lead,
                    json={"expected_version": item["version"], "reason_code": "photo_unclear", "notes": "Retake"})
    assert r.status_code == 200 and r.json()["status"] == "correction"

    # The executive edits it, keeping the old photo and adding one.
    mine = client.get("/api/v1/visits", headers=ex).json()[0]
    assert mine["status"] == "correction" and mine["team_lead_comment"] == "Retake"
    r = save_visit(client, ex, ref=v["id"], photos=1, keep_photos=[mine["photos"][0]["url"]])
    assert r.status_code == 200, r.text
    assert r.json()["status"] == "pending" and len(r.json()["photos"]) == 2
    assert r.json()["history"][0]["title"] == "Resubmitted for approval"

    current = client.get(f"/api/v1/visits/{v['id']}", headers=lead).json()
    r = client.post(f"/api/v1/approvals/{v['id']}/approve", headers=lead, json={"expected_version": current["version"]})
    assert r.status_code == 200 and r.json()["status"] == "approved"
    # Approving twice does nothing more.
    r = client.post(f"/api/v1/approvals/{v['id']}/approve", headers=lead, json={})
    assert r.status_code == 409

    targets = client.get("/api/v1/targets", headers=ex).json()
    assert targets["sales"] == {"label": "Sales value", "achieved": 12500.0, "goal": 100000.0, "is_money": True}
    visits = next(x for x in targets["targets"] if x["label"] == "Field visits")
    assert visits["achieved"] == 1
    assert sum(w["visits"] for w in targets["visits_per_week"]) == 1

    notes = client.get("/api/v1/notifications", headers=ex).json()
    assert any("approved" in n["title"] for n in notes["items"])


def test_version_conflict(client, org):
    ex = mobile_login(client, "EX-a1")
    lead = mobile_login(client, "TL-a")
    v = save_visit(client, ex).json()
    r = client.post(f"/api/v1/approvals/{v['id']}/approve", headers=lead, json={"expected_version": v["version"] + 5})
    assert r.status_code == 409 and r.json()["code"] == "VERSION_CONFLICT"


def test_other_team_lead_cannot_see_or_review(client, org):
    ex = mobile_login(client, "EX-a1")
    other = mobile_login(client, "TL-b")
    v = save_visit(client, ex).json()
    assert client.get(f"/api/v1/visits/{v['id']}", headers=other).status_code == 404
    assert client.post(f"/api/v1/approvals/{v['id']}/approve", headers=other, json={}).status_code == 404
    assert client.get(f"/api/v1/employees/{org['a1']}", headers=other).status_code == 404
    assert client.get("/api/v1/approvals/pending", headers=other).json()["count"] == 0
    # Another executive can't read it either.
    peer = mobile_login(client, "EX-a2")
    assert client.get(f"/api/v1/visits/{v['id']}", headers=peer).status_code == 404


def test_lead_cannot_review_own_visit_it_goes_to_admin(client, org):
    lead = mobile_login(client, "TL-a")
    v = save_visit(client, lead).json()
    r = client.post(f"/api/v1/approvals/{v['id']}/approve", headers=lead, json={})
    assert r.status_code == 403
    admin = admin_login(client)
    assert client.post(f"/api/v1/approvals/{v['id']}/approve", headers=admin, json={}).status_code == 200


def test_flagged_visit_must_be_escalated_then_admin_decides(client, org):
    ex = mobile_login(client, "EX-a1")
    lead = mobile_login(client, "TL-a")
    old = (datetime.now(UTC) - timedelta(hours=2)).isoformat()
    v = save_visit(client, ex, geo=geo(time=old)).json()
    assert v["flags"][0]["code"] == "late_location"
    r = client.post(f"/api/v1/approvals/{v['id']}/approve", headers=lead, json={})
    assert r.status_code == 409 and r.json()["code"] == "VISIT_FLAGGED"
    r = client.post(f"/api/v1/approvals/{v['id']}/escalate", headers=lead, json={"reason_code": "location_mismatch"})
    assert r.json()["status"] == "escalated"
    # The executive still sees it as waiting.
    assert client.get(f"/api/v1/visits/{v['id']}", headers=ex).json()["status"] == "pending"
    admin = admin_login(client)
    escalated = client.get("/api/v1/admin/visits?status=escalated", headers=admin).json()
    assert [x["id"] for x in escalated] == [v["id"]]
    r = client.post(f"/api/v1/approvals/{v['id']}/reject", headers=admin, json={"reason_code": "unverifiable_visit"})
    assert r.json()["status"] == "rejected"
    lead_notes = client.get("/api/v1/notifications", headers=lead).json()["items"]
    assert any("Admin resolved" in n["title"] for n in lead_notes)


def test_reason_code_required_and_validated(client, org):
    ex = mobile_login(client, "EX-a1")
    lead = mobile_login(client, "TL-a")
    v = save_visit(client, ex).json()
    r = client.post(f"/api/v1/approvals/{v['id']}/reject", headers=lead, json={"reason_code": "photo_unclear"})
    assert r.status_code == 422
    r = client.post(f"/api/v1/approvals/{v['id']}/reject", headers=lead, json={"reason_code": "other"})
    assert r.status_code == 422  # 'other' needs a note


def test_approved_visit_cannot_be_edited(client, org):
    ex = mobile_login(client, "EX-a1")
    lead = mobile_login(client, "TL-a")
    v = save_visit(client, ex).json()
    client.post(f"/api/v1/approvals/{v['id']}/approve", headers=lead, json={})
    r = save_visit(client, ex, ref=v["id"])
    assert r.status_code == 409 and r.json()["code"] == "VISIT_NOT_EDITABLE"


def test_photo_links_are_signed(client, org):
    ex = mobile_login(client, "EX-a1")
    v = save_visit(client, ex).json()
    url = v["photos"][0]["url"]
    path = url.split("testserver", 1)[1]
    assert client.get(path).status_code == 200
    assert client.get(path.replace("sig=", "sig=0")).status_code == 403
    bad_exp = path.split("?")[0] + "?exp=1&sig=abc"
    assert client.get(bad_exp).status_code == 403


def test_too_many_photos(client, org):
    ex = mobile_login(client, "EX-a1")
    r = save_visit(client, ex, photos=6)
    assert r.status_code == 422 and r.json()["code"] == "TOO_MANY_PHOTOS"


def test_retried_create_is_idempotent(client, org):
    ex = mobile_login(client, "EX-a1")
    a = save_visit(client, ex, client_visit_id="phone-123").json()
    b = save_visit(client, ex, client_visit_id="phone-123").json()
    assert a["id"] == b["id"]
    assert len(client.get("/api/v1/visits", headers=ex).json()) == 1
