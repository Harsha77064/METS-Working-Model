import type { ReactNode } from 'react'
import type { Ctx, Page } from './layouts/context'
import { DashboardPage, AttendancePage, TrackingPage, VisitsPage } from './features/operations'
import { EmployeesPage, TeamsPage } from './features/people'
import { TargetsPage, PerformancePage } from './features/performance'
import { SalaryPage, PayrollPage } from './features/payroll'
import { ReportsPage, NotificationsPage, AuditPage, SettingsPage, ProfilePage, HelpPage } from './features/system'

// Which screen each sidebar entry opens.
export const pages: Record<Page, (ctx: Ctx) => ReactNode> = {
  'Dashboard': ctx => <DashboardPage ctx={ctx}/>,
  'Employees': ctx => <EmployeesPage ctx={ctx}/>,
  'Teams & Territories': ctx => <TeamsPage ctx={ctx}/>,
  'Attendance & Leave': ctx => <AttendancePage ctx={ctx}/>,
  'Live Tracking': ctx => <TrackingPage ctx={ctx}/>,
  'Field Visits': ctx => <VisitsPage ctx={ctx}/>,
  'Targets': ctx => <TargetsPage ctx={ctx}/>,
  'Performance': ctx => <PerformancePage ctx={ctx}/>,
  'Salary & Incentives': ctx => <SalaryPage ctx={ctx}/>,
  'Payroll': ctx => <PayrollPage ctx={ctx}/>,
  'Reports': ctx => <ReportsPage ctx={ctx}/>,
  'Notifications': ctx => <NotificationsPage ctx={ctx}/>,
  'Audit Logs': ctx => <AuditPage ctx={ctx}/>,
  'Settings': ctx => <SettingsPage ctx={ctx}/>,
  'My Profile': ctx => <ProfilePage ctx={ctx}/>,
  'Help Center': ctx => <HelpPage ctx={ctx}/>,
}
