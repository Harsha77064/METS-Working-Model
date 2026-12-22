from tests.conftest import PASSWORD, PHOTO, admin_login, mobile_login


def test_login_face_and_profile(client, org):
    headers = mobile_login(client, "EX-a1")
    me = client.get("/api/v1/me", headers=headers).json()
    assert me["employee_id"] == "EX-a1"
    assert me["role"] == "Market Executive"
    assert me["team_lead"] == "Lead a"
    assert me["mobile"] == "+91 98XXX XX210"


def test_wrong_password_is_401_with_detail(client, org):
    r = client.post("/api/v1/auth/login", json={"login": "EX-a1", "password": "nope"})
    assert r.status_code == 401
    assert r.json()["detail"] == "Wrong login ID or password."
    r = client.post("/api/v1/auth/login", json={"login": "nobody", "password": "nope"})
    assert r.status_code == 401


def test_login_token_is_single_use(client, org):
    token = client.post("/api/v1/auth/login", json={"login": "EX-a1", "password": PASSWORD}).json()["login_token"]
    files = {"selfie": ("s.png", PHOTO, "image/png")}
    assert client.post("/api/v1/auth/face", data={"login_token": token}, files=files).status_code == 200
    r = client.post("/api/v1/auth/face", data={"login_token": token}, files=files)
    assert r.status_code == 401 and r.json()["code"] == "CHALLENGE_USED"


def test_login_token_is_not_an_access_token(client, org):
    token = client.post("/api/v1/auth/login", json={"login": "EX-a1", "password": PASSWORD}).json()["login_token"]
    assert client.get("/api/v1/me", headers={"Authorization": f"Bearer {token}"}).status_code == 401


def test_non_image_selfie_rejected(client, org):
    token = client.post("/api/v1/auth/login", json={"login": "EX-a1", "password": PASSWORD}).json()["login_token"]
    r = client.post("/api/v1/auth/face", data={"login_token": token}, files={"selfie": ("s.jpg", b"hello", "image/jpeg")})
    assert r.status_code == 422 and r.json()["code"] == "FILE_TYPE"


def test_team_lead_code_field_works(client, org):
    r = client.post("/api/v1/auth/login", json={"team_lead_code": "TL-a", "password": PASSWORD})
    assert r.status_code == 200 and r.json()["role"] == "team_lead"


def test_logout_revokes_token(client, org):
    headers = mobile_login(client, "EX-a1")
    assert client.post("/api/v1/auth/logout", headers=headers).status_code == 200
    assert client.get("/api/v1/me", headers=headers).status_code == 401


def test_refresh_rotates(client, org):
    token = client.post("/api/v1/auth/login", json={"login": "EX-a1", "password": PASSWORD}).json()["login_token"]
    tokens = client.post("/api/v1/auth/face", data={"login_token": token},
                         files={"selfie": ("s.png", PHOTO, "image/png")}).json()
    r = client.post("/api/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]})
    assert r.status_code == 200
    assert client.get("/api/v1/me", headers={"Authorization": f"Bearer {r.json()['access_token']}"}).status_code == 200
    # The old refresh token no longer works.
    assert client.post("/api/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]}).status_code == 401


def test_admin_must_use_admin_login(client, org):
    r = client.post("/api/v1/auth/login", json={"login": "ADM-1", "password": PASSWORD})
    assert r.status_code == 403
    assert client.post("/api/v1/auth/admin/login", json={"login": "EX-a1", "password": PASSWORD}).status_code == 403
    admin_login(client)


def test_change_password(client, org):
    headers = mobile_login(client, "EX-a1")
    r = client.post("/api/v1/auth/change-password", headers=headers,
                    json={"current_password": PASSWORD, "new_password": "NewPass@123"})
    assert r.status_code == 200
    r = client.post("/api/v1/auth/login", json={"login": "EX-a1", "password": "NewPass@123"})
    assert r.status_code == 200


def test_roles_are_enforced(client, org):
    ex = mobile_login(client, "EX-a1")
    assert client.get("/api/v1/admin/employees", headers=ex).status_code == 403
    assert client.get("/api/v1/approvals/pending", headers=ex).status_code == 403
    assert client.get("/api/v1/me").status_code == 401
