# METS: Marketing Executive Tracking System

Everything for METS (FieldForce) in one place: the backend, the admin dashboard, the mobile app and the project documents.

| Folder | What it is | Built with |
| --- | --- | --- |
| [`backend`](backend) | API and database for both apps | Python, FastAPI, PostgreSQL |
| [`apps/dashboard`](apps/dashboard) | Admin dashboard for head office | React, TypeScript, Vite |
| [`apps/mobile`](apps/mobile) | One mobile app for Market Executives and Team Leads. It opens the right screens for whoever signs in | Flutter |
| [`packages`](packages) | Code shared by the web frontends | TypeScript |
| [`tests/e2e`](tests/e2e) | Browser tests, one folder per app | Playwright |
| [`docs`](docs) | Budget, demo script and prototype screens | PDF |

### Repository layout

```
METS-Working-Model/
├── apps/
│   ├── dashboard/            # Admin dashboard (React + Vite)
│   │   └── src/
│   │       ├── features/     # One folder per area: operations, people, performance, payroll, system, auth
│   │       ├── layouts/      # Dashboard shell (sidebar, top bar) and shared page context
│   │       ├── routes.tsx    # Which page each sidebar item opens
│   │       └── main.tsx
│   └── mobile/               # Flutter app for Executives and Team Leads
├── backend/                  # FastAPI server
│   ├── app/
│   │   ├── api/v1/           # Routes: /auth, field (Executive), team-lead, /admin
│   │   ├── core/             # Settings, database, sign-in and roles, errors, time helpers
│   │   ├── models/           # SQLAlchemy tables
│   │   ├── schemas/          # Request bodies (Pydantic) and JSON responses
│   │   ├── services/         # Business rules: attendance, visits, targets, payroll, photos, face check
│   │   └── main.py
│   ├── alembic/              # Database migrations
│   ├── tests/                # pytest
│   └── pyproject.toml
├── packages/                 # Shared by the web frontends
│   ├── ui/                   # Cards, tabs, dialogs, editable cells, formatters
│   ├── api-client/           # Typed fetch wrapper with token refresh
│   ├── config/               # Shared TypeScript settings
│   └── types/                # Shapes of the API responses
├── tests/e2e/                # Playwright suites, one folder per app (dashboard/)
├── docs/
├── docker-compose.yml        # Database + backend + dashboard in containers
└── package.json              # npm workspaces root
```

How the pieces fit:

```
 Mobile app (phone)  ──┐
                       ├──>  Backend  (port 8000)  ──>  PostgreSQL
 Admin dashboard     ──┘     http://<PC>:8000/api/v1
 (browser, port 5173)
```

The backend must be running before either app can sign in.

---

## 1. Install the tools (once)

| Tool | Version | Check it with |
| --- | --- | --- |
| [Git](https://git-scm.com/downloads) | any | `git --version` |
| [Python](https://www.python.org/downloads/) | 3.12 or later | `py --version` |
| [PostgreSQL](https://www.postgresql.org/download/) | 16 or later | `psql --version` |
| [Node.js](https://nodejs.org/) | 20 or later | `node --version` |
| [Flutter](https://docs.flutter.dev/get-started/install) | stable | `flutter --version` |

Flutter is only needed if you want to build the app yourself (see [step 5](#5-get-the-mobile-app)).

## 2. Download the code

```powershell
git clone https://github.com/Harsha77064/METS-Working-Model.git
cd METS-Working-Model
```

## 3. Set up and start the backend (first time)

Open PowerShell in the `backend` folder.

1. Create the database (it asks for your PostgreSQL password):

   ```powershell
   psql -U postgres -c "CREATE DATABASE mets;"
   ```

2. Create a virtual environment and install the packages:

   ```powershell
   py -m venv .venv
   .venv\Scripts\pip install -r requirements.txt
   ```

3. Create your settings file:

   ```powershell
   copy .env.example .env
   ```

   Open `.env` in a text editor and change:
   - `DATABASE_URL`: put your PostgreSQL password and the database name, for example `postgresql+psycopg://postgres:YOUR_PASSWORD@localhost:5432/mets`
   - `SECRET_KEY`: a long random string. Make one with `.venv\Scripts\python -c "import secrets; print(secrets.token_urlsafe(48))"`
   - `FACE_CHECK_ENABLED=false` if you don't want selfie steps at sign-in and check-in

   `.env` holds your password. It is git-ignored, so never commit or share it.

4. Create the tables, then your first admin account (it asks for a name, a login ID, an optional email and a password):

   ```powershell
   .venv\Scripts\alembic upgrade head
   .venv\Scripts\python -m app.create_admin
   ```

   Want sample data to explore instead? Use `.venv\Scripts\python -m app.seed` in place of `app.create_admin`. The demo logins are listed in [backend/README.md](backend/README.md#demo-logins).

5. Start the server:

   ```powershell
   .venv\Scripts\uvicorn app.main:app --host 0.0.0.0 --port 8000
   ```

   Leave this window open. To check it, open http://localhost:8000/api/v1/health. It should show `{"ok":true}`.

## 4. Start the admin dashboard

Open a **second** PowerShell window in the main `METS-Working-Model` folder (the repository root). The dashboard and the shared packages install together from there:

```powershell
npm install
npm run dev
```

Open **http://localhost:5173** and sign in with the admin account from step 3. `npm install` is only needed the first time.

Then set up your people: **Teams** first, then **Employees** (Team Leads and Executives). Each employee's ID and password is what they use to sign in on the mobile app.

## 5. Get the mobile app

### Option A: download the ready-made APK

1. Go to the [Releases page](https://github.com/Harsha77064/METS-Working-Model/releases/latest).
2. Under **Assets**, tap `METS-FieldForce-debug.apk` to download it.
3. Open the downloaded file on your Android phone. If Android asks, allow **Install unknown apps** for your browser or file manager.
4. If an older FieldForce app is installed, uninstall it first.

> **Important:** the server address is built into the APK when it is made. The ready-made APK connects to the PC it was built for, so it only works on that PC's Wi-Fi network. On any other network, build your own (Option B).

### Option B: build the APK for your own PC

1. Find your PC's Wi-Fi address:

   ```powershell
   ipconfig | Select-String IPv4
   ```

2. In the `apps\mobile` folder, build with that address (replace `192.168.0.191` with yours):

   ```powershell
   flutter pub get
   flutter build apk --debug --dart-define=API_BASE_URL=http://192.168.0.191:8000/api/v1
   ```

3. The APK is at `build\app\outputs\flutter-apk\app-debug.apk`. Copy it to your phone (USB, Google Drive or WhatsApp **as a document**) and install it.

If your PC's address changes later (Wi-Fi routers can hand out a new one), build the APK again.

### Option C: run the app in Chrome on the PC

No phone needed. In the `apps\mobile` folder:

```powershell
flutter run -d chrome --web-port 5200 --dart-define=API_BASE_URL=http://localhost:8000/api/v1
```

## 6. Every time after that

Once everything is set up, you only need two windows:

```powershell
# Window 1, in backend
.venv\Scripts\uvicorn app.main:app --host 0.0.0.0 --port 8000
```

```powershell
# Window 2, in the repository root
npm run dev
```

Then open http://localhost:5173 and the app on your phone. Press **Ctrl + C** in each window to stop.

## Run everything with Docker (optional)

If you have [Docker Desktop](https://www.docker.com/products/docker-desktop/), this starts PostgreSQL, the backend and the dashboard together, with no Python or Node setup:

```powershell
docker compose up --build
docker compose exec backend python -m app.create_admin
```

The API container does not run database migrations during startup. Compose runs the separate `migrate` service and waits for it to complete successfully before starting the backend. For an existing deployment, review and back up the database before applying migrations.

Then open http://localhost:5173. Set `POSTGRES_PASSWORD` and `SECRET_KEY` in a `.env` file in the repository root before using it for anything beyond a demo.

## Running the tests

| What | Where | Command |
| --- | --- | --- |
| Backend | `backend` | `.venv\Scripts\pip install -r requirements-dev.txt`, then `.venv\Scripts\pytest` (see [backend/README.md](backend/README.md)) |
| Dashboard type check | repository root | `npm run typecheck` |
| Dashboard in a browser | repository root | `npm run test:e2e` (uses the Chrome installed on the PC). For the full admin walkthrough, set `$env:E2E_ADMIN_LOGIN` and `$env:E2E_ADMIN_PASSWORD` to an admin account first |
| Mobile app | `apps\mobile` | `flutter test` |

## Trying a full demo

1. On the dashboard, create a Team, a Team Lead and an Executive.
2. On the phone, sign in as the Executive, **check in**, and submit a **visit**.
3. Sign in as the Team Lead and **approve** the visit.
4. On the dashboard, show **Field Visits**, **Live Tracking**, **Attendance** and **Salary & Incentives**.

## Troubleshooting

| Problem | Fix |
| --- | --- |
| `port 8000 is already in use` | The backend is already running. Use that one, or close the other window |
| Dashboard says "Network error" | The backend (window 1) isn't running |
| Phone can't connect | Phone and PC on the same Wi-Fi? APK built with the PC's current address? When Windows Firewall asks about Python, click **Allow**. On a Public network, allow Python on Public networks too |
| Phone says the app file is unsupported | Send the APK as a **document**, not as media, and install it from a file manager |
| `npm`, `flutter` or `psql` not recognised | Close and reopen PowerShell after installing, or add the tool to PATH |
| Sign-in fails right after setup | Run `alembic upgrade head` and `python -m app.create_admin` again (step 3.4) |

More detail on each part: [backend/README.md](backend/README.md) (API, rules, tests) and the READMEs in the other folders.

## History

Each project keeps its full commit history from its earlier repository (`git log --follow` shows it through the move into this layout):
[METS-Backend](https://github.com/Harsha77064/METS-Backend),
[METS-admin-dashboard](https://github.com/Harsha77064/METS-admin-dashboard) and
[FieldForce-Marketing-Executive-Tracking-System](https://github.com/Harsha77064/FieldForce-Marketing-Executive-Tracking-System).
