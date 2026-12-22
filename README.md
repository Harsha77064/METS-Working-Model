# METS: Marketing Executive Tracking System

Everything for METS in one place: the backend, the admin dashboard, the mobile app and the project documents.

| Folder | What it is | Built with |
| --- | --- | --- |
| [`METS-backend`](METS-backend) | API and database for both apps | Python, FastAPI, PostgreSQL |
| [`Meets-admin`](Meets-admin) | Admin dashboard for head office | React, TypeScript, Vite |
| [`Flutter-Project-METS`](Flutter-Project-METS) | One mobile app for Market Executives and Team Leads; it opens the right screens for whoever signs in | Flutter |
| [`Docs`](Docs) | Budget, demo script and prototype screens | PDF |

## Run it

1. **Backend:** follow [METS-backend/README.md](METS-backend/README.md). Create a PostgreSQL database, copy `.env.example` to `.env`, then create the first admin with `python -m app.create_admin`. Set `FACE_CHECK_ENABLED=false` to turn off the selfie steps.
2. **Dashboard:** in `Meets-admin`, run `npm install`, then `npm run dev`, and open `http://localhost:5173`.
3. **Mobile app:** in `Flutter-Project-METS`, build with your PC's address:
   `flutter build apk --debug --dart-define=API_BASE_URL=http://<your-PC-IP>:8000/api/v1`

You need Git, Python 3.12 or later, PostgreSQL, Node.js and Flutter.

## History

Each folder keeps its full commit history from its earlier repository:
[METS-Backend](https://github.com/Harsha77064/METS-Backend),
[METS-admin-dashboard](https://github.com/Harsha77064/METS-admin-dashboard) and
[FieldForce-Marketing-Executive-Tracking-System](https://github.com/Harsha77064/FieldForce-Marketing-Executive-Tracking-System).
