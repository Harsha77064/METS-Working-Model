import { useCallback, useEffect, useMemo, useState, type FormEvent } from 'react'
import { Activity, ArrowRight, Bell, BriefcaseBusiness, Check, CircleHelp, ClipboardCheck, Clock3, Ellipsis, FileBarChart, Gauge, LayoutDashboard, MapPin, Menu, Search, Settings, ShieldCheck, TriangleAlert, Users, Wallet, X } from 'lucide-react'
import { API_BASE, api, savedProfile, setSignedOutHandler, signIn, signOut, type ApiDashboard, type ApiEmployee, type ApiTeam, type Profile } from './api'
import { initials, type Ctx, type Page } from './ui'
import { DashboardPage, AttendancePage, TrackingPage, VisitsPage } from './pages/operations'
import { EmployeesPage, TeamsPage } from './pages/people'
import { TargetsPage, PerformancePage } from './pages/performance'
import { SalaryPage, PayrollPage } from './pages/payroll'
import { ReportsPage, NotificationsPage, AuditPage, SettingsPage, ProfilePage, HelpPage } from './pages/system'

const sections: { label: string; items: { name: Page; icon: typeof LayoutDashboard }[] }[] = [
  { label: 'OVERVIEW', items: [{ name: 'Dashboard', icon: LayoutDashboard }] },
  { label: 'PEOPLE', items: [{ name: 'Employees', icon: Users }, { name: 'Teams & Territories', icon: BriefcaseBusiness }] },
  { label: 'OPERATIONS', items: [{ name: 'Attendance & Leave', icon: Clock3 }, { name: 'Live Tracking', icon: MapPin }, { name: 'Field Visits', icon: ClipboardCheck }] },
  { label: 'PERFORMANCE', items: [{ name: 'Targets', icon: Gauge }, { name: 'Performance', icon: Activity }] },
  { label: 'PAYROLL', items: [{ name: 'Salary & Incentives', icon: Wallet }, { name: 'Payroll', icon: Wallet }] },
  { label: 'SYSTEM', items: [{ name: 'Reports', icon: FileBarChart }, { name: 'Notifications', icon: Bell }, { name: 'Audit Logs', icon: ShieldCheck }, { name: 'Settings', icon: Settings }] },
]

const pages: Record<Page, (ctx: Ctx) => React.ReactNode> = {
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

function App() {
  const [profile, setProfile] = useState<Profile | null>(savedProfile)
  useEffect(() => setSignedOutHandler(() => setProfile(null)), [])
  if (!profile) return <SignIn onSignIn={setProfile}/>
  return <Shell profile={profile} onSignOut={async () => { await signOut(); setProfile(null) }}/>
}

function Shell({ profile, onSignOut }: { profile: Profile; onSignOut: () => void }) {
  const [page, setPage] = useState<Page>('Dashboard')
  const [employees, setEmployees] = useState<ApiEmployee[]>([])
  const [teams, setTeams] = useState<ApiTeam[]>([])
  const [peopleError, setPeopleError] = useState('')
  const [badges, setBadges] = useState({ visits: 0, unread: 0 })
  const [toast, setToast] = useState<{ text: string; error: boolean } | null>(null)
  const [query, setQuery] = useState('')
  const [mobileNav, setMobileNav] = useState(false)
  const [profileMenuOpen, setProfileMenuOpen] = useState(false)

  const notify = useCallback((text: string, error = false) => {
    setToast({ text, error })
    window.setTimeout(() => setToast(t => t?.text === text ? null : t), error ? 7000 : 3000)
  }, [])
  const fail = useCallback((e: unknown) => notify(e instanceof Error ? e.message : String(e), true), [notify])
  const reloadPeople = useCallback(async () => {
    try {
      const [e, t] = await Promise.all([api<ApiEmployee[]>('/admin/employees'), api<ApiTeam[]>('/admin/teams')])
      setEmployees(e); setTeams(t); setPeopleError('')
    } catch (err) { setPeopleError(err instanceof Error ? err.message : String(err)) }
  }, [])
  useEffect(() => { void reloadPeople() }, [reloadPeople])
  useEffect(() => {
    api<ApiDashboard>('/admin/dashboard?days=1').then(d => setBadges(b => ({ ...b, visits: d.visits.escalated }))).catch(() => {})
    api<{ unread: number }>('/notifications?unread_only=true&limit=1').then(n => setBadges(b => ({ ...b, unread: n.unread }))).catch(() => {})
  }, [page])

  const go = (next: Page) => { setPage(next); setMobileNav(false); setQuery(''); setProfileMenuOpen(false) }
  const staff = useMemo(() => employees.filter(e => e.role !== 'admin'), [employees])
  const ctx: Ctx = { profile, employees, staff, teams, reloadPeople, notify, fail, go, query, setQuery }
  const avatar = initials(profile.name)

  return <div className="app-shell">
    <aside className={`sidebar ${mobileNav ? 'sidebar-open' : ''}`}>
      <div className="brand"><div className="mets-logo">METS</div><div><b>Admin Console</b><span>Market Exec Tracking</span></div><button className="mobile-close icon-button" onClick={() => setMobileNav(false)} aria-label="Close menu"><X size={18}/></button></div>
      <nav className="nav">{sections.map(group => <div className="nav-group" key={group.label}><div className="nav-label">{group.label}</div>{group.items.map(item => { const Icon = item.icon; return <button key={item.name} className={`nav-item ${page === item.name ? 'active' : ''}`} onClick={() => go(item.name)}><Icon size={17}/><span>{item.name}</span>{item.name === 'Field Visits' && badges.visits > 0 && <em title="Escalated to you">{badges.visits}</em>}</button> })}</div>)}</nav>
      <div className="sidebar-bottom"><button className="help-card" onClick={() => go('Help Center')}><CircleHelp size={18}/><span><b>Need a hand?</b><small>Visit the help center</small></span><ArrowRight size={15}/></button><div className="profile-controls"><button className="profile" onClick={() => go('My Profile')}><div className="profile-avatar">{avatar}</div><span><b>{profile.name}</b><small>Administrator</small></span></button><button className="profile-more" aria-label="Profile menu" aria-expanded={profileMenuOpen} onClick={() => setProfileMenuOpen(open => !open)}><Ellipsis size={19}/></button>{profileMenuOpen && <div className="profile-menu"><button onClick={onSignOut}>Log out</button></div>}</div></div>
    </aside>{mobileNav && <button className="scrim" aria-label="Close navigation" onClick={() => setMobileNav(false)}/>}
    <main className="main-area">
      <header className="topbar"><div className="crumb"><button className="mobile-menu icon-button" onClick={() => setMobileNav(true)} aria-label="Open menu"><Menu size={20}/></button><div className="global-search"><Search size={17}/><input aria-label="Search this page" placeholder="Search this page..." value={query} onChange={e => setQuery(e.target.value)}/><kbd>/</kbd></div></div>
        <div className="top-actions"><button className="bell-button" onClick={() => go('Notifications')}>Bell <span>{badges.unread}</span></button><button className="admin-avatar admin-avatar-button" aria-label="Open my profile" onClick={() => go('My Profile')}>{avatar}</button><button className="admin-name admin-profile-link" onClick={() => go('My Profile')}><b>{profile.name}</b><small>Administrator</small></button><button className="btn btn-small" onClick={onSignOut}>Log out</button></div></header>
      <div className="page-content">
        {peopleError && <div className="load-note error-note"><TriangleAlert size={16}/><span>{peopleError}</span><button className="btn btn-small" onClick={() => void reloadPeople()}>Retry</button></div>}
        {pages[page](ctx)}
        <footer className="footer"><span>© 2026 METS · Market Exec Tracking</span><span>Connected to {API_BASE} <i className="live-dot"/> <button onClick={() => go('Help Center')}>Help center</button></span></footer>
      </div>
    </main>
    {toast && <div className={`toast ${toast.error ? 'toast-error' : ''}`}>{toast.error ? <TriangleAlert size={16}/> : <Check size={16}/>}{toast.text}<button onClick={() => setToast(null)} aria-label="Dismiss"><X size={14}/></button></div>}
  </div>
}

function SignIn({ onSignIn }: { onSignIn: (p: Profile) => void }) {
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [help, setHelp] = useState(false)
  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const form = new FormData(event.currentTarget)
    setBusy(true); setError('')
    try { onSignIn(await signIn(String(form.get('login')).trim(), String(form.get('password')), form.get('remember') === 'on')) }
    catch (e) { setError(e instanceof Error ? e.message : String(e)) }
    finally { setBusy(false) }
  }
  return <main className="signin-page">
    <section className="signin-brand-panel">
      <div className="signin-brand-copy">
        <span className="signin-eyebrow">METS · ADMIN CONSOLE</span>
        <h1>Field activity, verified.<br/>Targets and payroll, traceable.</h1>
        <p>Employees, teams, attendance with face verification, visit approvals, targets and payroll in one place.</p>
        <div className="signin-illustration" aria-hidden="true"><span>METS</span></div>
      </div>
    </section>
    <section className="signin-form-panel">
      <form className="signin-card" onSubmit={submit}>
        <h2>Sign in</h2>
        <p className="signin-description">Administrator accounts only. Team Leads and Executives use the mobile apps.</p>
        <label htmlFor="signin-login">Work email or employee ID</label>
        <input id="signin-login" name="login" placeholder="admin@company.com" autoComplete="username" required/>
        <label htmlFor="signin-password">Password</label>
        <input id="signin-password" name="password" type="password" placeholder="Enter your password" autoComplete="current-password" required/>
        <div className="signin-options"><label className="remember-option"><input type="checkbox" name="remember"/> Keep me signed in on this device</label><button type="button" className="text-button" onClick={() => setHelp(h => !h)}>Forgot password?</button></div>
        {help && <p className="signin-demo-note">Ask another administrator to reset your password from Employees, or reset it on the server.</p>}
        {error && <p className="signin-error" role="alert">{error}</p>}
        <button className="signin-submit" type="submit" disabled={busy}>{busy ? 'Signing in…' : 'Sign in'}</button>
        <p className="signin-demo-note">Signs in to the METS server at {API_BASE}.</p>
      </form>
    </section>
  </main>
}

export default App
