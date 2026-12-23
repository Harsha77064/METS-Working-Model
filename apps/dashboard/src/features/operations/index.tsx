import { useEffect, useState } from 'react'
import { ArrowRight, Download, MapPin, RefreshCw, Search } from 'lucide-react'
import { Area, AreaChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts'
import { ApiError, api, type ApiAttendanceRow, type ApiDashboard, type ApiHoliday, type ApiLive, type ApiPayrollLine, type ApiRequest, type ApiVisit } from '@mets/api-client'
import { Card, DialogFrame, LoadState, MapPlaceholder, PageHeading, Pill, Progress, Tabs, currency, downloadCsv, fmtDate, fmtDateTime, fmtTime, lastMonth, monthName, plural, thisMonth, titleCase, useLoad } from '@mets/ui'
import { type Ctx, type Page } from '../../layouts/context'

// ---------------------------------------------------------------- dashboard

export function DashboardPage({ ctx }: { ctx: Ctx }) {
  const [period, setPeriod] = useState('Today')
  const [teamName, setTeamName] = useState('All teams')
  const days = period === 'Today' ? 1 : period === 'Last 7 days' ? 7 : 30
  const dash = useLoad(() => api<ApiDashboard>(`/admin/dashboard?days=${days}`), [days])
  const live = useLoad(() => api<{ items: ApiLive[] }>('/admin/tracking/live'), [])
  const payMonth = lastMonth()
  const payroll = useLoad(() => api<{ items: ApiPayrollLine[]; total_net: number }>(`/admin/payroll/${payMonth}`), [payMonth])
  const d = dash.data
  if (!d) return <><PageHeading title="Dashboard" subtitle="Organisation overview"/><LoadState {...dash}/></>

  const team = d.teams.find(t => t.name === teamName)
  const submitted = d.visit_trend.reduce((n, x) => n + x.visits, 0)
  const approved = d.visit_trend.reduce((n, x) => n + x.approved, 0)
  const liveItems = (live.data?.items || []).filter(i => !team || i.team === team.name)
  const sharing = liveItems.filter(i => i.location?.freshness === 'live').length
  const latest = liveItems.map(i => i.location?.captured_at).filter(Boolean).sort().pop()
  const staffed = d.teams.filter(t => t.headcount > 0)
  const achievement = team ? team.achievement_pct : staffed.length ? staffed.reduce((n, t) => n + t.achievement_pct, 0) / staffed.length : 0
  const lines = payroll.data?.items || []
  const count = (s: string) => lines.filter(l => l.status === s).length
  const payStatus = !lines.length ? 'Not calculated yet' : ['calculated', 'verified', 'approved', 'paid'].filter(count).map(s => `${count(s)} ${s}`).join(' · ')
  const stats: { label: string; value: string; detail: string; page: Page }[] = [
    { label: 'Total headcount', value: String(team ? team.headcount : d.headcount), detail: 'Team Leads and field executives', page: 'Employees' },
    { label: 'Present today', value: String(team ? team.present : d.attendance.checked_in), detail: team ? `${teamName} · checked in` : `${d.attendance.late} late · ${d.attendance.on_leave} on leave`, page: 'Attendance & Leave' },
    { label: 'Sharing location now', value: String(sharing), detail: live.loading ? 'Loading…' : 'Checked in with a fresh GPS update', page: 'Live Tracking' },
    { label: period === 'Today' ? 'Visits today' : `Visits · ${period}`, value: String(submitted), detail: `Approved ${approved} · all teams`, page: 'Field Visits' },
    { label: 'Escalated to you', value: String(d.visits.escalated), detail: `${d.visits.pending} more waiting for Team Leads`, page: 'Field Visits' },
    { label: 'Target achievement', value: `${Math.round(achievement)}%`, detail: 'Field visits, this month', page: 'Targets' },
    { label: `Payroll — ${monthName(payMonth)}`, value: payroll.data ? currency(payroll.data.total_net) : '—', detail: payStatus, page: 'Payroll' },
  ]
  const attention = ([
    d.pending_reviews.attendance_exceptions && { tag: 'Attendance', tone: 'red', text: `${plural(d.pending_reviews.attendance_exceptions, 'face or attendance exception')} to review`, page: 'Attendance & Leave' },
    d.visits.escalated && { tag: 'Escalated', tone: 'amber', text: `${plural(d.visits.escalated, 'visit')} escalated to you by Team Leads`, page: 'Field Visits' },
    d.pending_reviews.leave && { tag: 'Leave', tone: 'gray', text: `${plural(d.pending_reviews.leave, 'leave request')} waiting`, page: 'Attendance & Leave' },
    count('calculated') && { tag: 'Payroll', tone: 'blue', text: `${monthName(payMonth)}: ${plural(count('calculated'), 'payroll line')} to verify`, page: 'Payroll' },
    lines.filter(l => l.status === 'verified' && !l.held).length && { tag: 'Payroll', tone: 'blue', text: `${monthName(payMonth)}: ${plural(lines.filter(l => l.status === 'verified' && !l.held).length, 'line')} awaiting your approval`, page: 'Payroll' },
    d.visits.pending && { tag: 'Visits', tone: 'gray', text: `${plural(d.visits.pending, 'visit')} with Team Leads for review`, page: 'Field Visits' },
  ].filter(Boolean) as { tag: string; tone: string; text: string; page: Page }[])
  const chart = d.visit_trend.map(x => ({ ...x, day: new Date(`${x.day}T00:00:00`).toLocaleDateString('en-GB', { day: '2-digit', month: 'short' }) }))
  const teamRows = d.teams.filter(t => !team || t.id === team.id)
  return <>
    <PageHeading title="Dashboard" subtitle={`Organisation overview · ${teamName} · ${period}`}>
      <select className="control" aria-label="Dashboard period" value={period} onChange={e => setPeriod(e.target.value)}><option>Today</option><option>Last 7 days</option><option>Last 30 days</option></select>
      <select className="control" aria-label="Dashboard team" value={teamName} onChange={e => setTeamName(e.target.value)}>{['All teams', ...d.teams.map(t => t.name)].map(t => <option key={t}>{t}</option>)}</select>
      <button className="btn" onClick={() => { dash.reload(); live.reload(); payroll.reload() }}><RefreshCw size={15}/>Refresh</button>
      <button className="btn" onClick={() => downloadCsv(`dashboard-${d.date}.csv`, ['Metric', 'Value', 'Details'], stats.map(s => [s.label, s.value, s.detail]))}><Download size={15}/>Export</button>
    </PageHeading>
    <div className="stats-grid">{stats.map(s => <Card className="stat-card" key={s.label} onClick={() => ctx.go(s.page)}><span>{s.label}</span><b>{s.value}</b><small>{s.detail}</small><small className="card-link-hint">Open {s.page} →</small></Card>)}</div>
    <div className="dashboard-grid">
      <Card className="chart-card"><div className="card-heading"><h2>Visits submitted and approved · {period}</h2></div>
        <div className="chart-legend"><span><i className="legend-blue"/>Visits submitted</span><span><i className="legend-green"/>Approved</span><b>{submitted} <small>{period === 'Today' ? 'today' : period}</small></b></div>
        <div className="chart-wrap">{chart.length ? <ResponsiveContainer width="100%" height="100%"><AreaChart data={chart} margin={{ top: 12, right: 10, left: -20, bottom: 0 }}><defs><linearGradient id="visitFill" x1="0" y1="0" x2="0" y2="1"><stop offset="0%" stopColor="#315be3" stopOpacity={.18}/><stop offset="95%" stopColor="#315be3" stopOpacity={0}/></linearGradient></defs><CartesianGrid vertical={false} stroke="#e6e9ef" strokeDasharray="4 5"/><XAxis dataKey="day" axisLine={false} tickLine={false} tick={{ fill: '#697484', fontSize: 11 }} dy={9}/><YAxis allowDecimals={false} axisLine={false} tickLine={false} tick={{ fill: '#697484', fontSize: 11 }}/><Tooltip contentStyle={{ border: '1px solid #d8dce5', borderRadius: 6, fontSize: 12 }}/><Area type="monotone" dataKey="visits" name="Submitted" stroke="#315be3" strokeWidth={2.5} fill="url(#visitFill)"/><Area type="monotone" dataKey="approved" name="Approved" stroke="#188a57" strokeWidth={2} fill="none"/></AreaChart></ResponsiveContainer> : <p className="load-note">No visits submitted in this period yet.</p>}</div>
        <div className="chart-footer"><span>All teams</span><button className="text-link" onClick={() => ctx.go('Reports')}>View report <ArrowRight size={14}/></button></div></Card>
      <Card className="attention-card"><div className="card-heading"><h2>Needs attention</h2><span className="count-pill red">{attention.length}</span></div>
        {attention.map(a => <div className="attention-row" key={a.text}><span className={`pill ${a.tone}`}>{a.tag}</span><b>{a.text}</b><button className="btn btn-small" onClick={() => ctx.go(a.page)}>Open</button></div>)}
        {!attention.length && <p className="load-note">Nothing needs your attention right now.</p>}</Card>
      <Card className="team-card"><div className="card-heading"><h2>Team performance — target achievement this month</h2><button className="text-link" onClick={() => ctx.go('Performance')}>Full analytics →</button></div>
        <div className="table-scroll"><table><thead><tr><th>Team</th><th>Lead</th><th>Present today</th><th>Visits (approved)</th><th>Achievement</th></tr></thead>
          <tbody>{teamRows.map(t => <tr key={t.id}><td><b>{t.name}</b></td><td>{t.lead || '—'}</td><td>{t.present}/{t.headcount}</td><td>{t.visits_approved}</td><td><Progress pct={t.achievement_pct}/></td></tr>)}</tbody></table></div>
        {!teamRows.length && <p className="load-note">No active teams yet.</p>}</Card>
      <Card className="map-card"><div className="card-heading"><h2>Live field snapshot</h2><button className="text-link" onClick={() => ctx.go('Live Tracking')}>Open tracking →</button></div>
        <div className="map-placeholder"><div className="map-roads"/><span className="map-marker marker-one"><MapPin size={24} fill="currentColor"/></span><span className="map-marker marker-two"><MapPin size={24} fill="currentColor"/></span><span className="map-marker marker-three"><MapPin size={24} fill="currentColor"/></span><b>{sharing} sharing location now</b></div>
        <small className="map-caption">{latest ? `Last location update received: ${fmtTime(latest)}` : 'No location updates yet today'} · {d.attendance.checked_in} checked in</small></Card>
    </div>
  </>
}

// ---------------------------------------------------------------- attendance and leave

export function AttendancePage({ ctx }: { ctx: Ctx }) {
  const [tab, setTab] = useState('daily')
  const [month, setMonth] = useState(thisMonth())
  const summary = useLoad(() => api<{ items: ApiAttendanceRow[] }>(`/admin/attendance/summary?month=${month}`), [month])
  const exceptions = useLoad(() => api<ApiRequest[]>('/admin/attendance/exceptions?status='), [])
  const leave = useLoad(() => api<ApiRequest[]>('/admin/leave?status='), [])
  const year = month.slice(0, 4)
  const holidays = useLoad(() => api<ApiHoliday[]>(`/admin/holidays?year=${year}`), [year])
  const [holidayName, setHolidayName] = useState('')
  const [holidayDate, setHolidayDate] = useState('')

  const decide = async (kind: 'leave' | 'exception', r: ApiRequest, decision: 'approve' | 'reject') => {
    try {
      const updated = await api<ApiRequest>(kind === 'leave' ? `/admin/leave/${r.id}/${decision}` : `/admin/attendance/exceptions/${r.id}/${decision}`, { method: 'POST', body: { note: null } })
      ;(kind === 'leave' ? leave : exceptions).setData(list => list && list.map(x => x.id === r.id ? updated : x))
      ctx.notify(`${r.employee.name}'s request was ${updated.status}.`)
    } catch (e) { ctx.fail(e) }
  }
  const pendingFirst = (list: ApiRequest[]) => [...list].sort((a, b) => Number(b.status === 'pending') - Number(a.status === 'pending'))
  const q = ctx.query.toLowerCase()
  const match = (r: ApiRequest) => `${r.employee.name} ${r.employee.code}`.toLowerCase().includes(q)
  const faces = pendingFirst((exceptions.data || []).filter(r => r.kind === 'face' && match(r)))
  const corrections = pendingFirst((exceptions.data || []).filter(r => r.kind === 'correction' && match(r)))
  const leaves = pendingFirst((leave.data || []).filter(match))
  const pending = (list: ApiRequest[]) => list.filter(r => r.status === 'pending').length

  const reviewTable = (items: ApiRequest[], kind: 'leave' | 'exception', state: { loading: boolean; error: string; reload: () => void }) => <>
    <LoadState {...state} empty={!items.length && 'No requests.'}/>
    {items.length > 0 && <div className="table-scroll"><table><thead><tr><th>REQUEST</th><th>EMPLOYEE</th><th>DATE</th><th>DETAIL</th><th>STATUS</th><th>ACTION</th></tr></thead>
      <tbody>{items.map(r => <tr key={r.id}><td>#{r.id}</td><td>{r.employee.name}<br/><small>{r.employee.code}</small></td>
        <td>{kind === 'leave' ? `${fmtDate(r.start_date)}${r.end_date !== r.start_date ? ` – ${fmtDate(r.end_date)}` : ''}` : fmtDate(r.work_date)}</td>
        <td>{kind === 'leave' ? `${titleCase(r.leave_type || 'leave')} leave · ${plural(r.days || 1, 'day')}${r.reason ? ` · ${r.reason}` : ''}` : r.detail || (r.kind === 'face' ? 'Face verification failed' : 'Attendance correction')}</td>
        <td><Pill tone={r.status === 'pending' ? 'amber' : r.status === 'approved' ? 'green' : 'red'}>{titleCase(r.status)}</Pill></td>
        <td>{r.status === 'pending' && <><button className="btn btn-small" onClick={() => void decide(kind, r, 'approve')}>Approve</button> <button className="btn btn-small" onClick={() => void decide(kind, r, 'reject')}>Reject</button></>}</td></tr>)}</tbody></table></div>}
  </>

  const rows = (summary.data?.items || []).filter(r => `${r.employee.name} ${r.employee.code} ${r.team || ''}`.toLowerCase().includes(q))
  const total = (k: 'present' | 'late' | 'absent' | 'leave') => rows.reduce((n, r) => n + r[k], 0)
  return <>
    <PageHeading title="Attendance & Leave" subtitle="Check-in / check-out, corrections, leave and exceptions"/>
    <Tabs value={tab} onChange={setTab} items={[['daily', 'Monthly attendance'], ['face', `Face exceptions (${pending(faces)})`], ['corrections', `Corrections (${pending(corrections)})`], ['leave', `Leave requests (${pending(leaves)})`], ['holidays', 'Holidays']]}/>
    {tab === 'daily' ? <>
      <div className="month-control"><label>Attendance month <input className="control" type="month" value={month} onChange={e => e.target.value && setMonth(e.target.value)}/></label><span>Work days follow each team's schedule; holidays and weekly offs are excluded</span></div>
      <div className="mini-stats">{[['Present days', total('present') + total('late')], ['Absent days', total('absent')], ['Leave days', total('leave')], ['Late arrivals', total('late')]].map(([a, b]) => <Card key={a}><span>{a}</span><b>{b}</b></Card>)}</div>
      <Card className="module-card"><LoadState {...summary} empty={!rows.length && 'No attendance for this month.'}/>
        {rows.length > 0 && <div className="table-scroll"><table><thead><tr><th>EMPLOYEE</th><th>ID</th><th>TEAM</th><th>WORKING DAYS</th><th>PRESENT</th><th>ABSENT</th><th>LEAVE</th><th>LATE</th><th>ATTENDANCE</th></tr></thead>
          <tbody>{rows.map(r => <tr key={r.employee.id}><td>{r.employee.name}</td><td>{r.employee.code}</td><td>{r.team || '—'}</td><td>{r.working_days}</td><td>{r.present + r.late}</td><td>{r.absent}</td><td>{r.leave}</td><td>{r.late}</td><td>{r.attendance_pct}%</td></tr>)}</tbody></table></div>}</Card>
    </> : tab === 'face' ? <Card><h2>Face verification exceptions</h2>{reviewTable(faces, 'exception', exceptions)}</Card>
      : tab === 'corrections' ? <Card><h2>Attendance corrections</h2>{reviewTable(corrections, 'exception', exceptions)}</Card>
      : tab === 'leave' ? <Card><h2>Leave requests</h2>{reviewTable(leaves, 'leave', leave)}</Card>
      : <Card><h2>Holiday calendar {year}</h2>
        <form className="inline-form" onSubmit={async e => {
          e.preventDefault()
          try { await api('/admin/holidays', { method: 'POST', body: { name: holidayName, date: holidayDate, type: 'Company' } }); setHolidayName(''); setHolidayDate(''); holidays.reload(); ctx.notify('Holiday added.') } catch (err) { ctx.fail(err) }
        }}><input className="control" placeholder="Holiday name" value={holidayName} onChange={e => setHolidayName(e.target.value)} required/><input className="control" type="date" value={holidayDate} onChange={e => setHolidayDate(e.target.value)} required/><button className="btn btn-primary">Add holiday</button></form>
        <LoadState {...holidays} empty={!holidays.data?.length && `No holidays in ${year} yet.`}/>
        {!!holidays.data?.length && <div className="table-scroll"><table><thead><tr><th>HOLIDAY</th><th>DATE</th><th>TYPE</th><th/></tr></thead>
          <tbody>{holidays.data.map(h => <tr key={h.id}><td>{h.name}</td><td>{fmtDate(h.date)}</td><td>{h.type}</td><td><button className="btn btn-small" onClick={async () => { try { await api(`/admin/holidays/${h.id}`, { method: 'DELETE' }); holidays.reload(); ctx.notify(`${h.name} removed.`) } catch (err) { ctx.fail(err) } }}>Remove</button></td></tr>)}</tbody></table></div>}
        <p className="detail-note">Change the year with the month picker on Monthly attendance.</p></Card>}
  </>
}

// ---------------------------------------------------------------- live tracking

// One pin per person sharing a location, placed by their coordinates relative to each other.
// Hovering (or focusing) a pin shows the person's name.
function TrackingMap({ people, selectedId, onSelect }: { people: ApiLive[]; selectedId?: number; onSelect: (id: number) => void }) {
  const pts = people.map(p => ({ p, lat: p.location!.latitude, lng: p.location!.longitude }))
  const lats = pts.map(x => x.lat), lngs = pts.map(x => x.lng)
  const [minLat, maxLat, minLng, maxLng] = [Math.min(...lats), Math.max(...lats), Math.min(...lngs), Math.max(...lngs)]
  const spread = (v: number, lo: number, hi: number) => hi - lo < 1e-6 ? 0.5 : (v - lo) / (hi - lo)
  return <div className="map-placeholder larger"><div className="map-roads"/>
    {pts.map(({ p, lat, lng }) => {
      const left = 12 + spread(lng, minLng, maxLng) * 76, top = 12 + (1 - spread(lat, minLat, maxLat)) * 70
      const live = p.location!.freshness === 'live'
      return <button type="button" key={p.employee.id} className={`map-pin ${live ? 'pin-live' : 'pin-stale'} ${selectedId === p.employee.id ? 'pin-selected' : ''}`}
        style={{ left: `${left}%`, top: `${top}%` }} aria-label={`${p.employee.name}${live ? '' : ' (stale)'}`} onClick={() => onSelect(p.employee.id)}>
        <MapPin size={26} fill="currentColor"/><span className="pin-tip">{p.employee.name}</span></button>
    })}
    {!pts.length && <b>No one is sharing a location right now</b>}
  </div>
}

export function TrackingPage({ ctx }: { ctx: Ctx }) {
  const live = useLoad(() => api<{ items: ApiLive[] }>('/admin/tracking/live'), [])
  const [selectedId, setSelectedId] = useState<number | null>(null)
  const { reload } = live
  useEffect(() => { const t = window.setInterval(reload, 60000); return () => window.clearInterval(t) }, []) // eslint-disable-line react-hooks/exhaustive-deps
  const rows = (live.data?.items || []).filter(i => `${i.employee.name} ${i.team}`.toLowerCase().includes(ctx.query.toLowerCase()))
    .sort((a, b) => Number(!!b.location) - Number(!!a.location))
  const active = rows.find(i => i.employee.id === selectedId) || rows[0]
  const loc = active?.location
  const tone = (i: ApiLive) => i.location ? (i.location.freshness === 'live' ? 'green' : 'amber') : 'gray'
  const label = (i: ApiLive) => i.location ? (i.location.freshness === 'live' ? 'Live' : 'Stale') : titleCase(i.attendance_status)
  return <>
    <PageHeading title="Live Tracking" subtitle="Live / last-known location during check-in to check-out only"><button className="btn" onClick={reload}><RefreshCw size={15}/>Refresh</button></PageHeading>
    <div className="toolbar"><div className="module-search"><Search size={16}/><input placeholder="Find employee..." value={ctx.query} onChange={e => ctx.setQuery(e.target.value)}/></div><span className="detail-note">Refreshes every minute. Locations are shared only while someone is checked in.</span></div>
    <div className="split-layout tracking-layout">
      <Card className="big-map"><TrackingMap people={rows.filter(r => r.location)} selectedId={active?.employee.id} onSelect={setSelectedId}/></Card>
      <div>
        <Card><h2>Field staff ({rows.filter(r => r.location).length} sharing of {rows.length})</h2><LoadState {...live} empty={!rows.length && 'No active team members.'}/>
          {rows.map(i => <button className={`person-row tracking-person ${active?.employee.id === i.employee.id ? 'selected-row' : ''}`} key={i.employee.id} onClick={() => setSelectedId(i.employee.id)}><b>{i.employee.name}<small>{i.team}{i.location ? ` · ${fmtTime(i.location.captured_at)}` : ''}</small></b><Pill tone={tone(i)}>{label(i)}</Pill></button>)}</Card>
        {active && <Card><h2>{active.employee.name}</h2>
          <p>Today <b className="right-note">{titleCase(active.attendance_status)}</b></p>
          {loc ? <><p>Last location <b className="right-note">{loc.latitude.toFixed(5)}, {loc.longitude.toFixed(5)}</b></p><p>GPS accuracy <b className="right-note">{loc.accuracy_m != null ? `±${Math.round(loc.accuracy_m)} m` : '—'}</b></p><p>Updated <b className="right-note">{fmtTime(loc.captured_at)}</b></p>
            <a className="btn" href={`https://www.google.com/maps?q=${loc.latitude},${loc.longitude}`} target="_blank" rel="noreferrer"><MapPin size={15}/>Open in Google Maps</a></> : <p>Not sharing a location right now.</p>}
        </Card>}
      </div>
    </div>
  </>
}

// ---------------------------------------------------------------- field visits

const STATUS: Record<ApiVisit['status'], { label: string; tone: 'green' | 'amber' | 'red' | 'blue' | 'gray' }> = {
  pending: { label: 'With Team Lead', tone: 'amber' }, escalated: { label: 'Escalated to you', tone: 'red' },
  correction: { label: 'Correction requested', tone: 'blue' }, approved: { label: 'Approved', tone: 'green' }, rejected: { label: 'Rejected', tone: 'gray' },
}
const REASONS: Record<string, [string, string][]> = {
  'request-correction': [['photo_unclear', 'Photo unclear'], ['photo_missing', 'Photo missing'], ['details_incorrect', 'Details incorrect'], ['other', 'Other']],
  reject: [['outside_assigned_area', 'Outside assigned area'], ['duplicate_visit', 'Duplicate visit'], ['unverifiable_visit', 'Visit cannot be verified'], ['other', 'Other']],
}
const evidence = (v: ApiVisit) => v.flags.length ? v.flags[0].message : v.geo?.accuracy_m != null ? `GPS ±${Math.round(v.geo.accuracy_m)} m` : 'No GPS'

export function VisitsPage({ ctx }: { ctx: Ctx }) {
  const visits = useLoad(() => api<ApiVisit[]>('/admin/visits?limit=2000'), [])
  const [tab, setTab] = useState('escalated')
  const [activeId, setActiveId] = useState<string | null>(null)
  const [viewOpen, setViewOpen] = useState(false)
  const [action, setAction] = useState<'' | 'request-correction' | 'reject'>('')
  const [reason, setReason] = useState('')
  const [notes, setNotes] = useState('')
  const [busy, setBusy] = useState(false)
  const list = visits.data || []
  const count = (s: string) => list.filter(v => v.status === s).length
  const q = ctx.query.toLowerCase()
  const visible = list.filter(v => (tab === 'all' || v.status === tab) && `${v.id} ${v.employee.name} ${v.outlet_name} ${v.area || ''}`.toLowerCase().includes(q))
  const active = list.find(v => v.id === activeId) || visible[0] || null
  const leadOf = (v: ApiVisit) => ctx.employees.find(e => e.id === v.employee.id)?.lead?.name || '—'
  const select = (v: ApiVisit) => { setActiveId(v.id); setAction(''); setReason(''); setNotes('') }

  const decide = async (act: 'approve' | 'request-correction' | 'reject') => {
    if (!active) return
    setBusy(true)
    try {
      const updated = await api<ApiVisit>(`/approvals/${active.id}/${act}`, { method: 'POST', body: { expected_version: active.version, reason_code: act === 'approve' ? null : reason, notes: notes.trim() || null } })
      visits.setData(l => l && l.map(v => v.id === updated.id ? updated : v))
      ctx.notify(`${updated.id} · ${STATUS[updated.status].label}.`)
      setAction(''); setReason(''); setNotes('')
    } catch (e) { ctx.fail(e); if (e instanceof ApiError && e.code === 'VERSION_CONFLICT') visits.reload() } finally { setBusy(false) }
  }
  const exportCsv = () => downloadCsv('visits.csv', ['Visit', 'Executive', 'Outlet', 'Area', 'Purpose', 'Submitted', 'Status', 'Evidence', 'Order value'], visible.map(v => [v.id, v.employee.name, v.outlet_name, v.area, v.purpose, fmtDateTime(v.submitted_at), STATUS[v.status].label, evidence(v), v.order_value]))

  return <>
    <PageHeading title="Field Visits" subtitle="Monitor Team Lead decisions and decide visits escalated to you" action="Export" onAction={exportCsv}><button className="btn" onClick={visits.reload}><RefreshCw size={15}/>Refresh</button></PageHeading>
    <Tabs value={tab} onChange={k => { setTab(k); setActiveId(null) }} items={[['escalated', `Escalated to you (${count('escalated')})`], ['pending', `With Team Leads (${count('pending')})`], ['correction', `Corrections (${count('correction')})`], ['rejected', `Rejected (${count('rejected')})`], ['approved', `Approved (${count('approved')})`], ['all', `All (${list.length})`]]}/>
    <Card className="module-card"><LoadState {...visits} empty={!visible.length && 'No visits here.'}/>
      {visible.length > 0 && <div className="table-scroll"><table><thead><tr><th>VISIT</th><th>EXECUTIVE</th><th>OUTLET</th><th>SUBMITTED</th><th>EVIDENCE</th><th>STATUS</th><th/></tr></thead>
        <tbody>{visible.map(v => <tr key={v.id} className={active?.id === v.id ? 'selected-row' : ''} onClick={() => select(v)}><td>{v.id}</td><td>{v.employee.name}</td><td>{v.outlet_name}{v.area ? <><br/><small>{v.area}</small></> : null}</td><td>{fmtDateTime(v.submitted_at)}</td><td>{evidence(v)}</td><td><Pill tone={STATUS[v.status].tone}>{STATUS[v.status].label}</Pill></td><td><button className="btn btn-small" onClick={e => { e.stopPropagation(); select(v); setViewOpen(true) }}>View</button></td></tr>)}</tbody></table></div>}
      {list.length >= 2000 && <p className="detail-note">Showing the latest 2,000 visits. Use Reports to export a full month.</p>}</Card>
    {active && <Card className="selected-detail">
      <h2>{active.id} · {active.outlet_name} <Pill tone={STATUS[active.status].tone}>{STATUS[active.status].label}</Pill></h2>
      <p>{active.employee.name} · {active.purpose}{active.order_value ? ` · order ${currency(active.order_value)}` : ''}</p>
      <p>Created {fmtDateTime(active.created_at)} · Submitted {fmtDateTime(active.submitted_at)}{active.location ? ` · ${active.location}` : ''}</p>
      {active.photos[0] ? <img className="evidence-image" src={active.photos[0].url} alt={`Visit photo for ${active.outlet_name}`}/> : <div className="photo-placeholder">No photo attached.</div>}
      <p>Team Lead: {leadOf(active)} · {evidence(active)}{active.photos.length > 1 ? ` · ${active.photos.length} photos (View shows all)` : ''}</p>
      {active.flags.length > 0 && <p className="detail-note">Flags: {active.flags.map(f => f.message).join('; ')}</p>}
      {active.team_lead_comment && <p className="detail-note">Last comment: {active.team_lead_comment}</p>}
      {active.allowed_actions.length ? <>
        <div className="inline-form">
          {active.allowed_actions.includes('approve') && <button className="btn btn-primary" disabled={busy} onClick={() => void decide('approve')}>Approve</button>}
          {active.allowed_actions.includes('request-correction') && <button className={`btn ${action === 'request-correction' ? 'tab-active' : ''}`} disabled={busy} onClick={() => { setAction('request-correction'); setReason('') }}>Request correction</button>}
          {active.allowed_actions.includes('reject') && <button className={`btn ${action === 'reject' ? 'tab-active' : ''}`} disabled={busy} onClick={() => { setAction('reject'); setReason('') }}>Reject</button>}
        </div>
        {action && <div className="inline-form">
          <label>Reason<select className="control" value={reason} onChange={e => setReason(e.target.value)}><option value="">Choose a reason</option>{REASONS[action].map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
          <label>Note to the executive{reason === 'other' ? ' (required)' : ''}<textarea className="control" value={notes} onChange={e => setNotes(e.target.value)} placeholder="What should they fix or know?"/></label>
          <button className="btn btn-primary" disabled={busy || !reason || (reason === 'other' && !notes.trim())} onClick={() => void decide(action)}>{action === 'reject' ? 'Confirm rejection' : 'Send back for correction'}</button>
        </div>}
      </> : <p className="detail-note">{active.status === 'pending' ? 'Waiting for the Team Lead. They can escalate it to you.' : 'No decision needed.'}</p>}
    </Card>}
    {viewOpen && active && <DialogFrame title={`${active.id} · Visit evidence`} description={`${active.employee.name} · ${active.outlet_name} · ${fmtDateTime(active.created_at)}`} onClose={() => setViewOpen(false)}>
      <div className="dialog-form">
        {active.photos.map(p => <img key={p.id} className="evidence-image" src={p.url} alt={p.label || 'Visit photo'}/>)}
        {!active.photos.length && <div className="photo-placeholder">No photo attached.</div>}
        <p>Purpose: {active.purpose} · {evidence(active)}{active.contact_person ? ` · Contact: ${active.contact_person}` : ''}</p>
        {active.notes && <p>Notes: {active.notes}</p>}
        <h3>History</h3>
        {active.history.map((h, i) => <p key={i}><b>{h.title}</b> · {h.by} · {fmtDateTime(h.time)}{h.note ? ` — ${h.note}` : ''}</p>)}
        <button className="btn" onClick={() => setViewOpen(false)}>Done</button>
      </div>
    </DialogFrame>}
  </>
}
