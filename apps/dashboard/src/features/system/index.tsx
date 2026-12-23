import { useState, type FormEvent } from 'react'
import { Search } from 'lucide-react'
import { API_BASE, api, type ApiAttendanceRow, type ApiAudit, type ApiNotification, type ApiPayrollLine, type ApiTarget, type ApiVisit } from '@mets/api-client'
import { Card, LoadState, PageHeading, Pill, Tabs, downloadCsv, fmtDateTime, monthRange, thisMonth, titleCase, useLoad } from '@mets/ui'
import { type Ctx, type Page } from '../../layouts/context'

// ---------------------------------------------------------------- reports

type Table = { headers: string[]; rows: (string | number | null)[][] }
const REPORTS = [
  { key: 'attendance', name: 'Attendance report', note: 'Present, late, leave and absent days per employee' },
  { key: 'visits', name: 'Visit report', note: 'Every submitted visit with its outcome and evidence' },
  { key: 'targets', name: 'Target report', note: 'Assigned targets against approved actuals' },
  { key: 'payroll', name: 'Payroll report', note: 'Salary lines, incentives, deductions and payments' },
  { key: 'audit', name: 'Audit report', note: 'Sensitive actions taken during the month' },
]

async function buildReport(key: string, month: string, teamId: string, ctx: Ctx): Promise<Table> {
  const inTeam = (employeeId: number) => !teamId || String(ctx.employees.find(e => e.id === employeeId)?.team?.id) === teamId
  const { from, to } = monthRange(month)
  if (key === 'attendance') {
    const d = await api<{ items: ApiAttendanceRow[] }>(`/admin/attendance/summary?month=${month}${teamId ? `&team_id=${teamId}` : ''}`)
    return { headers: ['Employee', 'Code', 'Team', 'Working days', 'Present', 'Late', 'Leave', 'Absent', 'Attendance %'], rows: d.items.map(r => [r.employee.name, r.employee.code, r.team, r.working_days, r.present + r.late, r.late, r.leave, r.absent, r.attendance_pct]) }
  }
  if (key === 'visits') {
    const d = await api<ApiVisit[]>(`/admin/visits?from=${from}&to=${to}&limit=2000${teamId ? `&team_id=${teamId}` : ''}`)
    return { headers: ['Visit', 'Executive', 'Code', 'Outlet', 'Area', 'Purpose', 'Submitted', 'Status', 'GPS accuracy (m)', 'Flags', 'Order value', 'Photos'], rows: d.map(v => [v.id, v.employee.name, v.employee.code, v.outlet_name, v.area, v.purpose, fmtDateTime(v.submitted_at), titleCase(v.status), v.geo?.accuracy_m != null ? Math.round(v.geo.accuracy_m) : null, v.flags.map(f => f.message).join('; '), v.order_value, v.photos.length]) }
  }
  if (key === 'targets') {
    const d = await api<ApiTarget[]>(`/admin/targets?period=${month}`)
    return { headers: ['Employee', 'Code', 'Metric', 'Target', 'Achieved', 'Remaining', 'Achievement %'], rows: d.filter(t => inTeam(t.employee_id)).map(t => [t.employee.name, t.employee.code, t.label, t.target, t.achieved, t.remaining, t.achievement_pct]) }
  }
  if (key === 'payroll') {
    const d = await api<{ items: ApiPayrollLine[] }>(`/admin/payroll/${month}`)
    return { headers: ['Employee', 'Code', 'Paid days', 'Working days', 'Fixed', 'Performance', 'Attendance bonus', 'Deductions', 'Adjustment', 'Net', 'Status', 'Paid on', 'Payment ref'], rows: d.items.filter(l => inTeam(l.employee.id)).map(l => [l.employee.name, l.employee.code, l.paid_days, l.working_days, l.fixed, l.performance, l.attendance_bonus, l.deductions, l.adjustment, l.net, l.held ? 'held' : l.status, l.paid_on, l.payment_ref]) }
  }
  const d = await api<{ items: ApiAudit[] }>('/admin/audit-logs?limit=500')
  return { headers: ['Time', 'Actor', 'Action', 'Entity', 'Entity ID', 'Detail'], rows: d.items.filter(a => a.created_at.slice(0, 7) === month).map(a => [fmtDateTime(a.created_at), a.actor?.name || 'System', a.action, a.entity, a.entity_id, JSON.stringify(a.detail)]) }
}

export function ReportsPage({ ctx }: { ctx: Ctx }) {
  const [report, setReport] = useState('attendance')
  const [month, setMonth] = useState(thisMonth())
  const [teamId, setTeamId] = useState('')
  const [preview, setPreview] = useState<Table | null>(null)
  const [busy, setBusy] = useState(false)
  const [exported, setExported] = useState<string[]>([])
  const meta = REPORTS.find(r => r.key === report)!
  const run = async (download: boolean) => {
    setBusy(true)
    try {
      const t = await buildReport(report, month, teamId, ctx)
      setPreview(t)
      if (download) {
        const name = `${report}-${month}${teamId ? `-${ctx.teams.find(x => String(x.id) === teamId)?.name.replace(/\W+/g, '-')}` : ''}.csv`
        downloadCsv(name, t.headers, t.rows); setExported(x => [name, ...x])
      }
    } catch (e) { ctx.fail(e) } finally { setBusy(false) }
  }
  return <>
    <PageHeading title="Reports" subtitle="Run, preview and export as CSV (opens in Excel)"/>
    <div className="report-tiles">{REPORTS.map(r => <Card key={r.key}><h2>{r.name}</h2><p>{r.note}</p><button className="control" onClick={() => { setReport(r.key); setPreview(null) }}>{report === r.key ? 'Selected' : 'Select'}</button></Card>)}</div>
    <div className="split-layout">
      <Card><h2>Report builder — {meta.name}</h2>
        <div className="form-grid"><label>Month<input className="control" type="month" value={month} onChange={e => { if (e.target.value) { setMonth(e.target.value); setPreview(null) } }}/></label>
          <label>Team<select className="control" value={teamId} onChange={e => { setTeamId(e.target.value); setPreview(null) }} disabled={report === 'audit'}><option value="">All teams</option>{ctx.teams.map(t => <option key={t.id} value={t.id}>{t.name}</option>)}</select></label></div>
        <button className="btn btn-primary" disabled={busy} onClick={() => void run(false)}>Run preview</button> <button className="btn" disabled={busy} onClick={() => void run(true)}>Export CSV</button>
        {preview ? <div className="table-scroll"><p className="detail-note">{preview.rows.length} rows{preview.rows.length > 20 ? ' · showing the first 20' : ''}</p><table><thead><tr>{preview.headers.map(h => <th key={h}>{h.toUpperCase()}</th>)}</tr></thead><tbody>{preview.rows.slice(0, 20).map((r, i) => <tr key={i}>{r.map((c, j) => <td key={j}>{c ?? '—'}</td>)}</tr>)}</tbody></table></div> : <div className="report-preview">{busy ? 'Building…' : 'Run a preview to see the first rows here.'}</div>}
      </Card>
      <Card><h2>Exported this session</h2>{exported.length ? exported.map((n, i) => <p key={`${n}-${i}`}>{n} <span className="pill green right-note">Downloaded</span></p>) : <p>Nothing exported yet.</p>}</Card>
    </div>
  </>
}

// ---------------------------------------------------------------- notifications

export function NotificationsPage({ ctx }: { ctx: Ctx }) {
  const [tab, setTab] = useState('inbox')
  const inbox = useLoad(() => api<{ items: ApiNotification[]; unread: number }>('/notifications?limit=100'), [])
  const sent = useLoad(() => api<{ items: ApiAudit[] }>('/admin/audit-logs?entity=notification&limit=20'), [])
  const [busy, setBusy] = useState(false)
  const markRead = async (n: ApiNotification) => {
    if (n.read) return
    try { await api(`/notifications/${n.id}`, { method: 'PATCH' }); inbox.setData(d => d && { ...d, unread: d.unread - 1, items: d.items.map(x => x.id === n.id ? { ...x, read: true } : x) }) } catch (e) { ctx.fail(e) }
  }
  const markAll = async () => { for (const n of inbox.data?.items.filter(x => !x.read) || []) await markRead(n); ctx.notify('All messages marked read.') }
  const send = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const form = event.currentTarget
    const f = new FormData(form)
    const teamId = String(f.get('audience'))
    setBusy(true)
    try {
      const r = await api<{ sent: number }>('/admin/notifications/broadcast', { method: 'POST', body: { title: String(f.get('title')).trim(), body: String(f.get('body') || '').trim() || null, team_id: teamId ? Number(teamId) : null } })
      form.reset(); sent.reload(); ctx.notify(`Announcement sent to ${r.sent} people. They see it in their app.`)
    } catch (e) { ctx.fail(e) } finally { setBusy(false) }
  }
  const items = inbox.data?.items || []
  return <>
    <PageHeading title="Notifications" subtitle="Your inbox and announcements to employees" action="Mark all read" onAction={() => void markAll()}/>
    <Tabs value={tab} onChange={setTab} items={[['inbox', `Inbox (${inbox.data?.unread ?? 0} unread)`], ['broadcast', 'Send announcement']]}/>
    {tab === 'inbox' ? <Card><h2>Inbox</h2><LoadState {...inbox} empty={!items.length && 'No messages. Requests that need you show on the Dashboard under Needs attention.'}/>
      {items.map(n => <div className="person-row" key={n.id}><span className={`pill ${n.read ? 'gray' : 'blue'}`}>{n.read ? 'Read' : 'New'}</span><b>{n.title}<small>{n.body ? `${n.body} · ` : ''}{fmtDateTime(n.created_at)}</small></b>{!n.read && <button className="btn btn-small" onClick={() => void markRead(n)}>Mark read</button>}</div>)}</Card>
      : <div className="split-layout">
        <Card><h2>Announcement to employees</h2><form className="announce-form" onSubmit={send}>
          <label>Audience<select className="control" name="audience" defaultValue=""><option value="">All active employees ({ctx.staff.filter(e => e.status === 'active').length})</option>{ctx.teams.filter(t => t.status === 'active').map(t => <option key={t.id} value={t.id}>Team: {t.name}</option>)}</select></label>
          <label>Title<input className="control" name="title" maxLength={200} required placeholder="e.g. Office closed on Friday"/></label>
          <label className="announce-wide">Message<textarea className="control" name="body" rows={4} maxLength={2000} placeholder="Optional details"/></label>
          <div className="announce-wide announce-actions"><button className="btn btn-primary" type="submit" disabled={busy}>{busy ? 'Sending…' : 'Send announcement'}</button></div>
        </form><p className="detail-note">It appears in the notifications of the Executive and Team Lead apps.</p></Card>
        <Card><h2>Recently sent</h2><LoadState {...sent} empty={!sent.data?.items.length && 'Nothing sent yet.'}/>
          {sent.data?.items.map(a => <div className="person-row" key={a.id}><span className="pill blue">Sent</span><b>{String(a.detail.title || '')}<small>{a.detail.team_id ? `Team: ${ctx.teams.find(t => t.id === a.detail.team_id)?.name || a.detail.team_id}` : 'All employees'} · {String(a.detail.recipients ?? '?')} people · {fmtDateTime(a.created_at)}</small></b></div>)}</Card>
      </div>}
  </>
}

// ---------------------------------------------------------------- audit logs

const AUDIT_TABS: [string, string, (a: string) => boolean][] = [
  ['all', 'All', () => true],
  ['approvals', 'Approvals & decisions', a => /^(visit|leave|attendance_exception)\./.test(a)],
  ['targets', 'Target edits', a => a.startsWith('target.')],
  ['payroll', 'Salary & payroll', a => /^(payroll|salary-|incentive-|deduction-)/.test(a)],
  ['people', 'Employees & teams', a => /^(employee|team)\./.test(a)],
  ['logins', 'Logins', a => a.startsWith('auth.')],
]

export function AuditPage({ ctx }: { ctx: Ctx }) {
  const [tab, setTab] = useState('all')
  const logs = useLoad(() => api<{ items: ApiAudit[]; next_cursor: string | null }>('/admin/audit-logs?limit=200'), [])
  const [selectedId, setSelectedId] = useState<number | null>(null)
  const more = async () => {
    const cursor = logs.data?.next_cursor
    if (!cursor) return
    try { const next = await api<{ items: ApiAudit[]; next_cursor: string | null }>(`/admin/audit-logs?limit=200&before_id=${cursor}`); logs.setData(d => d && { items: [...d.items, ...next.items], next_cursor: next.next_cursor }) } catch (e) { ctx.fail(e) }
  }
  const test = AUDIT_TABS.find(t => t[0] === tab)![2]
  const q = ctx.query.toLowerCase()
  const rows = (logs.data?.items || []).filter(a => test(a.action) && `${a.actor?.name || ''} ${a.action} ${a.entity} ${a.entity_id || ''}`.toLowerCase().includes(q))
  const entry = rows.find(a => a.id === selectedId) || rows[0]
  return <>
    <PageHeading title="Audit Logs" subtitle="Read-only record of sensitive actions" action="Export" onAction={() => downloadCsv('audit-log.csv', ['Time', 'Actor', 'Action', 'Entity', 'Entity ID', 'Detail'], rows.map(a => [fmtDateTime(a.created_at), a.actor?.name || 'System', a.action, a.entity, a.entity_id, JSON.stringify(a.detail)]))}/>
    <Tabs value={tab} onChange={setTab} items={AUDIT_TABS.map(([k, l]) => [k, l])}/>
    <div className="toolbar"><div className="module-search"><Search size={16}/><input placeholder="Search actor, action, entity, ID..." value={ctx.query} onChange={e => ctx.setQuery(e.target.value)}/></div></div>
    <div className="split-layout">
      <Card className="module-card"><LoadState {...logs} empty={!rows.length && 'No entries.'}/>
        {rows.length > 0 && <div className="table-scroll"><table><thead><tr><th>TIME</th><th>ACTOR</th><th>ACTION</th><th>ENTITY</th></tr></thead>
          <tbody>{rows.map(a => <tr key={a.id} className={entry?.id === a.id ? 'selected-row' : ''} onClick={() => setSelectedId(a.id)}><td>{fmtDateTime(a.created_at)}</td><td>{a.actor?.name || 'System'}</td><td>{a.action}</td><td>{a.entity}{a.entity_id ? ` · ${a.entity_id}` : ''}</td></tr>)}</tbody></table></div>}
        {logs.data?.next_cursor && <button className="btn" onClick={() => void more()}>Load older entries</button>}</Card>
      <Card><h2>Entry detail</h2>{entry ? <>
        <p>Actor <b className="right-note">{entry.actor ? `${entry.actor.name} · ${entry.actor.code}` : 'System'}</b></p>
        <p>Action <b className="right-note">{entry.action}</b></p><p>Entity <b className="right-note">{entry.entity}{entry.entity_id ? ` · ${entry.entity_id}` : ''}</b></p><p>Time <b className="right-note">{fmtDateTime(entry.created_at)}</b></p>
        <pre className="report-preview audit-detail">{JSON.stringify(entry.detail, null, 2)}</pre></> : <p>Select an entry.</p>}
        <div className="detail-note">Entries cannot be edited or deleted.</div></Card>
    </div>
  </>
}

// ---------------------------------------------------------------- settings

type ServerSettings = Record<string, string | number | boolean>
export function SettingsPage({ ctx: _ctx }: { ctx: Ctx }) {
  const s = useLoad(() => api<ServerSettings>('/admin/settings'), [])
  const v = s.data
  const groups: [string, [string, string][]][] = v ? [
    ['Attendance & face check', [['Face check', v.face_check_enabled === false ? 'Off: password sign-in and GPS check-in, no selfies' : v.face_provider === 'stub' ? 'Stub: every selfie passes. Connect a provider before go-live.' : String(v.face_provider)], ['GPS reading must be taken within', `${v.gps_max_age_seconds} seconds of check-in`], ['GPS accuracy needed to check in', `${v.gps_max_accuracy_m} m or better`]]],
    ['Tracking & privacy', [['Tracking window', 'Check-in → check-out only'], ['Location shown as stale after', `${v.live_stale_minutes} minutes without an update`], ['Time zone', String(v.timezone)]]],
    ['Visit evidence rules', [['Photos per visit', `Up to ${v.max_visit_photos}`], ['Largest photo', `${v.max_upload_mb} MB · JPG or PNG`], ['Visit flagged when GPS is older than', `${v.visit_location_max_age_minutes} minutes`], ['Visit flagged when GPS accuracy is worse than', `${v.gps_max_accuracy_m} m`]]],
    ['Sessions & security', [['Sign-in lasts', `${Math.round(Number(v.access_token_minutes) / 60)} hours, renewed for up to ${v.refresh_token_days} days`], ['Photo links expire after', `${v.photo_link_minutes} minutes`], ['Server', API_BASE]]],
  ] : []
  return <>
    <PageHeading title="Settings" subtitle="The rules the server enforces for attendance, tracking, visits and sign-in"/>
    <LoadState {...s}/>
    <div className="split-layout">{groups.map(([title, rows]) => <Card key={title}><h2>{title}</h2>{rows.map(([k, val]) => <div className="setting-row" key={k}><span>{k}</span><b>{val}</b></div>)}</Card>)}</div>
    {v && <div className="detail-note">These values are set in the backend's .env file and apply to all three apps. Restart the server after changing them.</div>}
  </>
}

// ---------------------------------------------------------------- my profile

export function ProfilePage({ ctx }: { ctx: Ctx }) {
  const me = useLoad(() => api<{ name: string; employee_id: string; mobile: string | null; role: string; timezone: string }>('/auth/me'), [])
  const [busy, setBusy] = useState(false)
  const p = me.data
  const change = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const form = event.currentTarget
    const f = new FormData(form)
    if (f.get('next') !== f.get('confirm')) { ctx.fail(new Error('The new passwords don’t match.')); return }
    setBusy(true)
    try { await api('/auth/change-password', { method: 'POST', body: { current_password: f.get('current'), new_password: f.get('next') } }); form.reset(); ctx.notify('Password changed.') } catch (e) { ctx.fail(e) } finally { setBusy(false) }
  }
  const email = ctx.employees.find(e => e.id === ctx.profile.id)?.email
  return <>
    <PageHeading title="My Profile" subtitle="Your account details and administrator access"/>
    <div className="profile-page">
      <Card className="profile-summary"><div className="profile-large-avatar">{ctx.profile.name.split(/\s+/).map(x => x[0]).join('').slice(0, 2).toUpperCase()}</div><div><h2>{p?.name || ctx.profile.name}</h2><p>Administrator</p><Pill tone="green">Active account</Pill></div></Card>
      <LoadState {...me}/>
      <div className="profile-details-grid">
        <Card><h2>Personal details</h2><div className="profile-detail-row"><span>Full name</span><b>{p?.name || ctx.profile.name}</b></div><div className="profile-detail-row"><span>Work email</span><b>{email || 'Not set'}</b></div><div className="profile-detail-row"><span>Phone number</span><b>{p?.mobile || 'Not set'}</b></div></Card>
        <Card><h2>Account details</h2><div className="profile-detail-row"><span>Employee ID</span><b>{p?.employee_id || ctx.profile.employee_id}</b></div><div className="profile-detail-row"><span>Role</span><b>{p?.role || 'Admin'}</b></div><div className="profile-detail-row"><span>Time zone</span><b>{p?.timezone || '—'}</b></div></Card>
        <Card><h2>Change password</h2><form className="dialog-form" onSubmit={change}>
          <label>Current password<input className="control" name="current" type="password" autoComplete="current-password" required/></label>
          <label>New password<input className="control" name="next" type="password" autoComplete="new-password" minLength={8} required/></label>
          <label>Confirm new password<input className="control" name="confirm" type="password" autoComplete="new-password" minLength={8} required/></label>
          <button className="btn btn-primary" disabled={busy}>Change password</button></form></Card>
      </div>
    </div>
  </>
}

// ---------------------------------------------------------------- help

export function HelpPage({ ctx }: { ctx: Ctx }) {
  return <>
    <PageHeading title="Help Center" subtitle="Guidance for common METS admin tasks"/>
    <div className="mini-stats">{[['Employees', 'Add staff with an employee ID and temporary password, assign a team and salary structure.'], ['Payroll', 'Calculate a month, verify it, approve the batch and record payment.'], ['Notifications', 'Send an announcement to everyone or to one team.']].map(([title, description]) => <Card key={title}><span>{title}</span><p>{description}</p></Card>)}</div>
    <div className="split-layout">
      <Card><h2>Quick links</h2>{(['Employees', 'Payroll', 'Notifications', 'Salary & Incentives', 'Performance'] as Page[]).map(d => <div className="setting-row" key={d}><span>{d}</span><button className="btn btn-small" onClick={() => ctx.go(d)}>Open</button></div>)}</Card>
      <Card><h2>Common tasks</h2>
        <div className="detail-note">New team: Teams → Create team, then add its Team Lead from Employees with that team selected. The first Team Lead added to a team leads it.</div>
        <div className="detail-note">New employee: Employees → Add employee. They sign in to the mobile app with their employee ID and that password. When the face check is on, also upload a face reference photo from their record.</div>
        <div className="detail-note">Payroll: everyone needs a salary structure (Salary &amp; Incentives → Employee assignment). Then Payroll → choose the month → Calculate → Verify → Approve batch → Mark paid.</div>
        <div className="detail-note">Visits: Team Leads decide most visits. Flagged or disputed ones are escalated to you under Field Visits → Escalated to you.</div>
      </Card>
    </div>
  </>
}
