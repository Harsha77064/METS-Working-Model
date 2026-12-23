# METS backend

One FastAPI service and one PostgreSQL database for the mobile app and the admin dashboard of the Marketing Executive Tracking System:

| App | Repository | Who uses it |
| --- | --- | --- |
| Mobile app (Flutter) | [FieldForce-Marketing-Executive-Tracking-System](https://github.com/Harsha77064/FieldForce-Marketing-Executive-Tracking-System) | Market Executives and Team Leads; it opens the right screens for whoever signs in |
| Admin dashboard (React) | [METS-admin-dashboard](https://github.com/Harsha77064/METS-admin-dashboard) | Admins and HR |

The older, separate [Team Lead app](https://github.com/Harsha77064/METS-TeamleadApp) is now part of the mobile app and is not needed.

Once the server is running, interactive documentation for every endpoint is at **http://localhost:8000/api/v1/docs**.

## Run it on Windows

You need Python 3.12 or later and PostgreSQL (any recent version).

1. Create a database called `mets`, for example in pgAdmin or with:

   ```powershell
   psql -U postgres -c "CREATE DATABASE mets;"
   ```

2. In this folder, create a virtual environment and install the packages:

   ```powershell
   py -m venv .venv
   .venv\Scripts\pip install -r requirements-dev.txt
   ```

3. Copy `.env.example` to `.env`. Put your PostgreSQL password in `DATABASE_URL` and a long random string in `SECRET_KEY`:

   ```powershell
   copy .env.example .env
   .venv\Scripts\python -c "import secrets; print(secrets.token_urlsafe(48))"
   ```

4. Create the tables, then your admin account (it asks for the password):

   ```powershell
   .venv\Scripts\alembic upgrade head
   .venv\Scripts\python -m app.create_admin
   ```

   Add everyone else from the dashboard: Teams, then Employees. To explore with made-up data instead, use a separate database and run `.venv\Scripts\python -m app.seed` in place of `app.create_admin`.

5. Start the server:

   ```powershell
   .venv\Scripts\uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
   ```

### Demo logins

These are test values made by `app.seed`; they do not exist in a database set up with `app.create_admin`. Change or remove them before real use.

| App | Login | Password |
| --- | --- | --- |
| Admin dashboard | `admin@mets.local` | `Admin@12345` |
| Mobile app, as a Team Lead | `TL-2041` (Priya Sharma, Hyderabad West) | `Demo@1234` |
| Mobile app, as an Executive | `BDE-10427` (Ravi Kumar) | `Demo@1234` |

The other demo staff (`TL-2050`, `TL-2063`, `EMP-1001`, `EMP-1057`, `EMP-1090`, `EMP-0988`, `EMP-1120`) use `Demo@1234` too. The demo data includes last month's and this month's attendance, visits in every review state, targets, leave and attendance requests, and a paid payroll for last month. Run `python -m app.seed --reset` to start over.

## Connect the apps

Both are already connected to this API; start the server first.

- **Admin dashboard:** run `npm install`, then `npm run dev`, in the repository root and open `http://localhost:5173`. It uses `http://localhost:8000/api/v1` unless `VITE_API_BASE_URL` says otherwise. `localhost` on any port is allowed by CORS; add other origins to `CORS_ORIGINS` in `.env`.
- **Mobile app in a browser:** `flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8000/api/v1`. On the Android emulator use `http://10.0.2.2:8000/api/v1`.
- **Mobile app on a phone:** `flutter build apk --debug --dart-define=API_BASE_URL=http://<your-PC-IP>:8000/api/v1`, with the phone on the same Wi-Fi as the PC. The address is built into the APK, so build it again if the PC's address changes.

Debug builds of the app may use plain `http`. Release builds need an HTTPS server address.

## How it works

- **Sign-in (mobile apps):** `POST /auth/login` checks the password and returns a 5-minute `login_token`. `POST /auth/face` with that token and a selfie returns the `access_token` (12 hours) and a `refresh_token` (30 days, renewed with `POST /auth/refresh`). Admins use `POST /auth/admin/login` (password only). `POST /auth/logout` ends the session on the server.
- **Face check:** `FACE_CHECK_ENABLED=false` in `.env` switches it off: sign-in needs only the password and check-in only GPS, and the app stops asking for selfies (restart the server; no new app is needed). When it is on, every selfie is stored, and the check currently always matches. To use a real provider (AWS Rekognition, Azure Face, …), replace `verify_face()` in `app/services/face.py`. Admins can upload reference photos with `POST /admin/employees/{id}/face-enrollment`.
- **Attendance:** the server sets the official check-in time, decides "late" from the team's shift start, rejects GPS readings older than 2 minutes or less accurate than 100 m, and allows only one open shift per employee (a database rule). Monthly views count working days (the team's work days minus holidays) without a check-in as absent.
- **Visits:** `draft → pending → approved / correction / rejected / escalated`. Executives' visits go to their Team Lead and a lead's own visits go to Admin. Nobody can approve their own visit. Visits with a weak or old GPS reading are flagged, and a lead must escalate those to Admin instead of approving. Review actions need the visit's `version`, so two people can't overwrite each other's decision. Every change is kept in the visit's history.
- **Targets:** actual figures are always calculated from approved visits (count, order value, new outlets, collections) and attendance, so an approval counts exactly once.
- **Payroll:** `POST /admin/payroll/{YYYY-MM}/calculate` works out each employee's pay from their salary structure, attendance, target achievement, incentive slabs and deduction policies. Lines move `calculated → verified → approved → paid`, can be held or adjusted, and approved or paid lines are never recalculated. Paid lines appear in the mobile app's payslips. Team Leads verify each employee's month with `POST /payroll/recommendations`.
- **Photos:** stored in `UPLOAD_DIR` and served through links that expire after an hour, so `<img>` and `Image.network` work without a token. To move to S3, change `app/services/storage.py`.
- **Errors:** `{"detail": "message for the user", "code": "MACHINE_CODE"}`, with status 401 (log in again), 403, 404 (also used for records outside your team), 409 (state conflicts such as `ACTIVE_SHIFT_EXISTS` or `VERSION_CONFLICT`) or 422 (validation).
- **Audit log:** admin actions, review decisions and payroll changes are recorded and listed at `GET /admin/audit-logs`.

## Endpoints

All paths start with `/api/v1`.

| Area | Endpoints |
| --- | --- |
| Sign-in | `POST /auth/login`, `POST /auth/face`, `POST /auth/admin/login`, `POST /auth/refresh`, `POST /auth/logout`, `GET /auth/me`, `POST /auth/change-password` |
| Executive screens | `GET /me`, `GET /me/summary`, `GET /visits`, `POST /visits`, `PUT /visits/{id}`, `GET /attendance/today`, `GET /attendance?month=`, `POST /attendance/check-in`, `POST /attendance/check-out`, `GET /targets?month=`, `GET /payslips` |
| Field staff (both roles) | `GET /attendance/active`, `GET /attendance/my-history`, `POST /tracking/location`, `POST /leave`, `GET /leave`, `POST /attendance/exception-requests`, `GET /notifications`, `PATCH /notifications/{id}` |
| Team Lead screens | `GET /dashboard/team-lead`, `GET /teams`, `GET /teams/{id}/members`, `GET /employees/{id}`, `GET /attendance/team`, `GET /tracking/live`, `GET /approvals/pending`, `GET /visits?scope=team`, `GET /visits/{id}`, `POST /approvals/{id}/approve`, `.../request-correction`, `.../reject`, `.../escalate`, `GET /targets/achievement`, `GET /reports/performance`, `GET /employees/{id}/performance`, `POST /payroll/recommendations` |
| Admin dashboard | `GET /admin/dashboard`, employees (`GET/POST /admin/employees`, `GET/PATCH /admin/employees/{id}`, reset password, face enrolment), teams, `GET /admin/attendance/summary`, attendance exceptions and leave (list, approve, reject), holidays, `GET /admin/tracking/live`, `GET /admin/visits`, targets and `GET /admin/metrics`, salary structures, components, incentive rules, deduction policies, payroll (calculate, list, verify, approve, hold, release, adjust, pay), `GET /admin/audit-logs` |

## Tests

The tests run against a real PostgreSQL database and empty it before each test, so use a separate database:

```powershell
psql -U postgres -c "CREATE DATABASE mets_test;"
$env:TEST_DATABASE_URL = "postgresql+psycopg://postgres:YOUR_PASSWORD@localhost:5432/mets_test"
.venv\Scripts\python -m pytest
```

They cover sign-in and sessions, check-in and check-out rules, GPS checks, live tracking, the whole visit review cycle, team scoping, version conflicts, flagged visits and escalation, photo links, targets, payroll and payslips, and lead recommendations.

## Changing the database

Edit `app/models/tables.py`, then:

```powershell
.venv\Scripts\alembic revision --autogenerate -m "describe the change"
.venv\Scripts\alembic upgrade head
```

## Not built yet

- Real face matching and liveness detection (see `app/services/face.py`).
- Forgot-password emails or SMS. For now admins reset passwords with `POST /admin/employees/{id}/reset-password`.
- Payslip PDF download, Excel exports (the dashboard exports CSV), and push notifications (notifications are stored and listed, but not pushed to phones).
- `Idempotency-Key` headers. Retried visit uploads are made safe with `client_visit_id`, and check-in is protected by the one-open-shift rule.
- Quarterly targets (targets are monthly), reusable target plans, and outlet master data with geofences (outlets are free text).
- Rate limiting on sign-in. Add it at the proxy or with a library before going live.
- Background deletion of old selfies and GPS points (retention policy).
