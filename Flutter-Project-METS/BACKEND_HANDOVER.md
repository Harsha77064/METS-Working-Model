# FieldForce: backend handover

FieldForce is the employee app (Flutter, Android first) of the Marketing Executive Tracking System. All 11 screens work, and the app is ready to connect to a server: the network code is written, but it isn't connected to any server yet.

- **Without a server address** (the default), the app uses sample data stored inside the app.
- **With a server address**, every screen gets its data from the server through the endpoints below.

The paths and field names below are our suggestions. If your API is different, tell us, or change them in `lib/data/api_repository.dart`; no screen needs to change.

We need three things from you:

1. A test server address (HTTPS) and a test login.
2. The API documentation (FastAPI's `/docs` page).
3. Answers to the [questions](#questions-for-the-backend-team) at the end.

## Running the app against your server

```
flutter run --dart-define=API_BASE_URL=https://your-test-server/v1
```

The address is built into the app (`lib/config.dart`). Endpoint paths are added to it, so `/visits` becomes `https://your-test-server/v1/visits`.

## Where the code is

| File | What it does |
|---|---|
| `lib/data/repository.dart` | The list of everything the app asks the server for. Screens only use this. |
| `lib/data/api_repository.dart` | The endpoints: one function for each. **Change paths and field names here.** |
| `lib/data/api_client.dart` | Sends requests, adds the token and turns errors into messages. |
| `lib/data/token_store.dart` | Keeps the login token encrypted on the phone. |
| `lib/data/sample_repository.dart` | The sample data version, used when there is no server address. |
| `lib/models/` | The JSON reading (`fromJson`) and writing (`toJson`) for each kind of data. |
| `test/api_test.dart` | Tests every endpoint against a fake server. Run them with `flutter test`. |

## General rules

- **JSON** in both directions, with `snake_case` field names.
- **Times** in UTC with a `Z`: `2026-12-03T03:52:00Z`. The app shows them in local time.
- **Dates** without a time: `2026-12-03`. **Times of day**: `"09:30"`.
- **Money** in whole rupees: `12500`.
- **Login token**: the app sends `Authorization: Bearer <token>` with every request after the face check.
- **Errors**: send a 4xx or 5xx status with FastAPI's usual body, `{"detail": "Wrong password"}`. The app shows the `detail` text to the employee. A **401** logs the employee out on the phone.
- **Uploads** (selfie, visit photos) use `multipart/form-data`. Other data goes in a text field called `data`, which holds JSON. Photos are up to 1280 pixels wide.
- **Unknown values are skipped.** If a list item has an unknown status or is missing a required field, the app leaves out that one item and shows the rest. Any other unreadable answer shows the employee an error message.

## Endpoints

| Method and path | Sends | Returns |
|---|---|---|
| `POST /auth/login` | `{"login": "BDE-10427", "password": "..."}` | `{"login_token": "..."}` |
| `POST /auth/face` | Multipart: field `login_token`, file `selfie` | `{"matched": true, "access_token": "..."}` or `{"matched": false}` |
| `POST /auth/logout` | Nothing | Anything. The phone deletes its token even if this fails. |
| `GET /me` | | [Employee](#employee) |
| `GET /me/summary` | | [Home summary](#home-summary) |
| `GET /visits` | | List of [Visit](#visit), newest first |
| `POST /visits` | Multipart: `data` = [Visit input](#visit-input), files `photos` (0 to 5) | The saved [Visit](#visit) |
| `PUT /visits/{id}` | Same as `POST /visits` | The saved [Visit](#visit) |
| `GET /attendance/today` | | [Attendance day](#attendance-day), or `null` if not checked in |
| `GET /attendance?month=2026-12` | | [Attendance month](#attendance-month) |
| `POST /attendance/check-in` | Multipart: `data` = `{"geo": GPS reading}`, file `selfie` | [Attendance day](#attendance-day) |
| `POST /attendance/check-out` | `{}` | [Attendance day](#attendance-day) |
| `GET /targets?month=2026-12` | | [Target report](#target-report) |
| `GET /payslips` | | List of [Payslip](#payslip), newest first |

Not connected yet, because they need an endpoint from you: forgot password, change password and payslip PDF download.

## Data formats

Fields are required unless marked optional.

### Employee

```json
{
  "employee_id": "BDE-10427",
  "name": "Ravi Kumar",
  "role": "Market Executive",
  "mobile": "+91 98XXX XX210",
  "joined": "2025-03-12",
  "team_lead": "Priya Sharma",
  "territory": "Hyderabad West",
  "shift_start": "09:30",
  "shift_end": "18:30"
}
```

Optional: `mobile`, `team_lead`, `territory`.

### Home summary

```json
{
  "visits_done_today": 3,
  "visits_planned_today": 6,
  "sales": { "label": "Sales value", "achieved": 310000, "goal": 500000, "is_money": true }
}
```

`sales` is a [Target](#target-report).

### Visit

```json
{
  "id": "FV-2291",
  "outlet_name": "Sri Sai Traders",
  "area": "Kukatpally",
  "outlet_type": "Retailer",
  "status": "correction",
  "created_at": "2026-12-03T05:35:00Z",
  "location": "KPHB Colony, Kukatpally",
  "geo": { "latitude": 17.4933, "longitude": 78.3996, "accuracy_m": 8, "time": "2026-12-03T05:35:00Z" },
  "purpose": "Order booking",
  "contact_person": "Mr. Srinivas",
  "notes": "Will reorder next week.",
  "team_lead_comment": "Please add a shop-front photo.",
  "photos": [
    "https://files.example.com/visits/2291/1.jpg",
    { "url": "https://files.example.com/visits/2291/2.jpg", "label": "Counter" }
  ],
  "order_value": 12500,
  "history": [
    { "title": "Correction requested", "by": "Priya Sharma", "time": "2026-12-03T07:00:00Z", "status": "correction", "note": null }
  ]
}
```

- `status` is `draft`, `pending`, `approved`, `correction` or `rejected`.
- Optional: `area`, and every field from `location` down. Inside `history`, `status` and `note` are optional.
- `photos` can be plain links, or objects with a `url` and an optional `label`.
- `history` is newest first. The server writes it, for example "Submitted for approval" or "Resubmitted for approval".

### Visit input

What the app sends in the `data` field when a visit is saved:

```json
{
  "outlet_name": "Sri Sai Traders",
  "outlet_type": "Retailer",
  "purpose": "Order booking",
  "contact_person": "Mr. Srinivas",
  "notes": "Will reorder next week.",
  "order_value": 12500,
  "geo": {
    "latitude": 17.4933, "longitude": 78.3996, "accuracy_m": 8,
    "time": "2026-12-03T05:35:00.000Z", "place": "Kukatpally", "address": "KPHB Colony, Kukatpally"
  },
  "submit": true,
  "keep_photos": ["https://files.example.com/visits/2291/1.jpg"]
}
```

- `submit`: `true` sends it to the Team Lead (status `pending`); `false` saves a draft.
- `order_value` and `geo` can be `null`. When an edited visit's `geo` is `null`, keep its old location.
- `keep_photos`: links of the existing photos the employee kept. New photos come as `photos` files.
- When the phone is offline, `place` and `address` are the coordinates as text.
- A submitted visit always has a GPS reading and 1 to 5 photos in total. A draft can have neither.

### Attendance day

```json
{
  "date": "2026-12-03",
  "status": "present",
  "check_in": "2026-12-03T03:52:00Z",
  "check_out": null,
  "details": "6 visits · GPS verified",
  "geo": { "latitude": 17.4933, "longitude": 78.3996, "accuracy_m": 8, "time": "2026-12-03T03:52:00Z", "place": "KPHB Colony" }
}
```

- `status` is `present`, `late`, `leave` or `absent`.
- Optional: `check_in`, `check_out`, `details`, `geo`. Home shows `geo.place` after check-in.

### Attendance month

```json
{
  "month": "2026-11-01",
  "totals": { "present": 22, "late": 2, "leave": 1, "absent": 1 },
  "days": [ { "date": "2026-11-30", "status": "present", "check_in": "...", "check_out": "..." } ]
}
```

A missing total counts as 0. `days` is a list of [Attendance day](#attendance-day), newest first.

### Target report

```json
{
  "month": "2026-12-01",
  "sales": { "label": "Sales value", "achieved": 310000, "goal": 500000, "is_money": true },
  "targets": [
    { "label": "Field visits", "achieved": 58, "goal": 120 },
    { "label": "Attendance", "achieved": 22, "goal": 24, "unit": "days" }
  ],
  "visits_per_week": [ { "week": "W48", "visits": 26 }, { "week": "W49", "visits": 18 } ]
}
```

In each target, `is_money` (default `false`) and `unit` are optional. `visits_per_week` is oldest first.

### Payslip

```json
{
  "month": "2026-11-01",
  "credited_on": "2026-12-01",
  "account_ending": "4417",
  "earnings": { "Basic + HRA": 22000, "Target incentive": 4000 },
  "deductions": { "PF": 1800, "Professional tax": 200 },
  "paid_days": 25,
  "working_days": 26
}
```

The app shows the lines in the order sent and calculates net pay as earnings minus deductions. Send only the last 4 digits of the account number.

## What the server must decide

The app must not be trusted with these, because a modified app could fake them.

- Whether the password and face are correct, whether a live person is in front of the camera, and whether the phone is registered to the employee.
- The official check-in and check-out times, and whether a check-in is late. (The sample data counts anything after the shift start as late.)
- Visit numbers such as `FV-2291`, and the approval history.
- Who may change a visit: only drafts and corrections can be edited, and only a Team Lead approves.

## Questions for the backend team

1. How long does the login token last, and how is it renewed? Today the employee logs in again after a 401.
2. Should photos be uploaded to your API (as above), or straight to AWS S3 with a signed link?
3. Where do the outlet types and visit purposes come from? The app has fixed lists: Retailer, Distributor, Wholesaler; and Order booking, Follow-up, New outlet, Collection.
4. Are drafts stored on the server (as above) or only on the phone?
5. The design says location is recorded every 5 minutes between check-in and check-out. Is that needed for the first release? The app does not do it yet.
6. The design says check-in works offline and syncs later. Is that needed for the first release? The app does not do it yet.
7. Which endpoints will you provide for forgot password, change password and payslip PDF download?

## Before release

- Sign the app with a company key instead of the debug key (`android/app/build.gradle.kts`).
- Build it with the live server address: `flutter build apk --dart-define=API_BASE_URL=https://...`
