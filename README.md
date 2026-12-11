# METS Admin Dashboard

React, TypeScript and Vite admin dashboard prototype.

## Run locally

1. Install Node.js (LTS) if it is not installed.
2. Open this folder in VS Code and open its terminal.
3. Run `npm install`.
4. Run `npm run dev` and open the local URL shown in the terminal.

## Updated workflows

- Employee **Open** shows employee contact, role, team, attendance and target details.
- Attendance & Leave shows a selectable monthly attendance summary. Face exceptions, corrections, leave requests and holidays have working review or edit actions.
- Field Visits filters by status, opens visit details and supports previewing an uploaded image. Demo visit records have no image initially; attach one through **View**.
- Targets supports assignments, reusable plans and metric definitions.
- Salary & Incentives provides editable structures, components, incentive slabs, deduction policies and employee structure assignments.
- Payroll is calculated from the selected month's demo attendance, assigned salary structure, target attainment, incentive rules and deductions. Verify, approve, hold, adjust and payment recording controls update the prototype state.

All records are demo data held in browser memory. Changes reset when the page is refreshed; connect these workflows to the backend before production use.
