# FieldForce (METS mobile app)

One Flutter app for both field roles. The sign-in screen is shared; after the
face check, the server's answer decides which interface opens:

| Who signs in | Interface |
| --- | --- |
| Market Executive (employee), e.g. `BDE-10427` | Employee screens: check-in, visits, attendance, targets, salary |
| Team Lead, e.g. `TL-2041` | Team Lead screens: team, live map, visit reviews, targets, payroll recommendations, own field work |
| Admin | Refused: admins use the Admin dashboard |

The session is saved securely on the device, so reopening the app goes
straight to the right interface until the user logs out or the session ends.

## Run

Start the METS backend first (`METS-backend`, port 8000), then:

```powershell
flutter pub get
flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:8000/api/v1
```

Without `API_BASE_URL` the app uses built-in sample data, which has only the
employee interface.

Demo logins come from the backend's seed (`app/seed.py`).

### Android phone on the same Wi-Fi

```powershell
flutter build apk --debug --dart-define=API_BASE_URL=http://<PC Wi-Fi IP>:8000/api/v1
```

Debug builds may use plain HTTP on the local network. Release builds need an
HTTPS server address.

## Code layout

| Path | What it is |
| --- | --- |
| `lib/main.dart` | Start-up; picks the server or sample data. |
| `lib/role_home.dart` | Opens the interface for the signed-in role, restores a saved session, shared logout. |
| `lib/screens/`, `lib/data/`, `lib/services/` | Shared sign-in and the employee interface. |
| `lib/team_lead/` | The Team Lead interface (`shell.dart` is its five-tab home). |
| `test/` | Employee and role tests; `test/team_lead/` runs the Team Lead screens against a fake backend. |

## Check

```powershell
dart format lib test
flutter analyze
flutter test
```
