# METS Admin Dashboard

React, TypeScript and Vite admin dashboard for METS. It reads and writes real data through the
[METS backend](../../backend) (FastAPI + PostgreSQL).

## Run locally

1. Start the METS backend (see its README). By default it runs at `http://localhost:8000`.
2. Install Node.js (LTS) if it is not installed.
3. In the repository root run `npm install`, then `npm run dev`, and open the local URL shown.

Code layout: `src/features/` holds one folder per area (operations, people, performance, payroll, system, auth), `src/layouts/` the sidebar and top bar, and `src/routes.tsx` which page each menu item opens. Shared components, the API client and the response types come from `packages/ui`, `packages/api-client` and `packages/types`.
4. Sign in with an admin account (the backend's demo data has `admin@mets.local` / `Admin@12345`).

To use a backend somewhere else, create `.env.local` with:

```
VITE_API_BASE_URL=https://your-server.example.com/api/v1
```

## What is connected

Every page uses the backend; nothing is stored only in the browser.

- **Sign in** with email or employee ID. "Keep me signed in" keeps the session after the browser closes; sessions renew automatically.
- **Dashboard**: headcount, attendance today, live location count, visit trend, escalations, team achievement and last month's payroll.
- **Employees**: add (with employee ID and temporary password), move team, deactivate, upload a face reference photo, reset password.
- **Teams & Territories**: create and edit teams, Team Lead, territory, shift and work days.
- **Attendance & Leave**: monthly attendance, face exceptions, corrections and leave approvals, holiday calendar.
- **Live Tracking**: latest location of everyone checked in, refreshed every minute.
- **Field Visits**: all visits with photos and history; approve, send back or reject visits escalated to the admin.
- **Targets** and **Performance**: monthly targets with achievement computed from approved visits; team, Team Lead and employee views.
- **Salary & Incentives** and **Payroll**: structures, components, slabs, deductions, assignments; calculate → verify → approve → pay, with holds and adjustments.
- **Reports**: preview and CSV export for attendance, visits, targets, payroll and audit.
- **Notifications**: inbox and announcements to everyone or one team.
- **Audit Logs**, **Settings** (read-only server rules) and **My Profile** (change password).
