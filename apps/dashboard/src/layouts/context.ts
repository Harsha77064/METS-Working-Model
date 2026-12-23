import type { ApiEmployee, ApiTeam, Profile } from '@mets/api-client'

export type Page = 'Dashboard' | 'Employees' | 'Teams & Territories' | 'Attendance & Leave' | 'Live Tracking' | 'Field Visits' | 'Targets' | 'Performance' | 'Salary & Incentives' | 'Payroll' | 'Reports' | 'Notifications' | 'Audit Logs' | 'Settings' | 'My Profile' | 'Help Center'

// Shared state every page can use.
export type Ctx = {
  profile: Profile
  employees: ApiEmployee[]   // everyone, admins included
  staff: ApiEmployee[]       // Team Leads and Executives
  teams: ApiTeam[]
  reloadPeople: () => Promise<void>
  notify: (message: string) => void
  fail: (error: unknown) => void
  go: (page: Page) => void
  query: string
  setQuery: (q: string) => void
}
