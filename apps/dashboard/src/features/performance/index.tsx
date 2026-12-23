import { useState, type FormEvent } from 'react'
import { api, type ApiAttendanceRow, type ApiMetric, type ApiTarget, type ApiVisit } from '@mets/api-client'
import { BarList, Card, DialogFrame, EditableNumber, LoadState, PageHeading, Progress, Tabs, currency, downloadCsv, monthName, monthRange, thisMonth, useLoad } from '@mets/ui'
import { type Ctx } from '../../layouts/context'

const PLANS = [
  { name: 'Field activity plan', metric: 'eligible_visits', target: 100, note: 'Approved field visits in the month.' },
  { name: 'Sales plan', metric: 'sales', target: 500000, note: 'Order value on approved visits, in rupees.' },
  { name: 'New outlet plan', metric: 'new_outlets', target: 20, note: 'Outlets visited for the first time.' },
]

// ---------------------------------------------------------------- targets

export function TargetsPage({ ctx }: { ctx: Ctx }) {
  const [month, setMonth] = useState(thisMonth())
  const [tab, setTab] = useState('assignments')
  const targets = useLoad(() => api<ApiTarget[]>(`/admin/targets?period=${month}`), [month])
  const metrics = useLoad(() => api<ApiMetric[]>('/admin/metrics'), [])
  const [draft, setDraft] = useState<{ metric: string; target: number } | null>(null)
  const fmt = (t: ApiTarget, v: number) => t.is_money ? currency(v) : v.toLocaleString('en-IN')
  const rows = (targets.data || []).filter(t => `${t.employee.name} ${t.employee.code} ${t.label}`.toLowerCase().includes(ctx.query.toLowerCase()))
  const update = async (t: ApiTarget, target: number | null) => {
    if (!target || target <= 0) return
    try { const saved = await api<ApiTarget>(`/admin/targets/${t.id}`, { method: 'PATCH', body: { target } }); targets.setData(l => l && l.map(x => x.id === t.id ? saved : x)); ctx.notify('Target updated.') } catch (e) { ctx.fail(e) }
  }
  const remove = async (t: ApiTarget) => {
    try { await api(`/admin/targets/${t.id}`, { method: 'DELETE' }); targets.setData(l => l && l.filter(x => x.id !== t.id)); ctx.notify(`Target removed for ${t.employee.name}.`) } catch (e) { ctx.fail(e) }
  }
  return <>
    <PageHeading title="Targets" subtitle="Assign monthly targets to employees and track achievement from approved visits" action="Assign target" onAction={() => setDraft({ metric: 'eligible_visits', target: 100 })}>
      <input className="control" aria-label="Target month" type="month" value={month} onChange={e => e.target.value && setMonth(e.target.value)}/>
    </PageHeading>
    <Tabs value={tab} onChange={setTab} items={[['assignments', `Assignments · ${monthName(month)}`], ['plans', 'Target plans'], ['metrics', 'Metric types']]}/>
    {tab === 'assignments' ? <Card className="module-card"><LoadState {...targets} empty={!rows.length && `No targets for ${monthName(month)} yet. Use Assign target.`}/>
      {rows.length > 0 && <div className="table-scroll"><table><thead><tr><th>ASSIGNEE</th><th>METRIC</th><th>TARGET</th><th>ACHIEVED</th><th>REMAINING</th><th>ACHIEVEMENT</th><th/></tr></thead>
        <tbody>{rows.map(t => <tr key={t.id}><td>{t.employee.name}<br/><small>{t.employee.code}</small></td><td>{t.label}</td><td><EditableNumber value={t.target} onSave={v => void update(t, v)}/></td><td>{fmt(t, t.achieved)}</td><td>{fmt(t, t.remaining)}</td><td><Progress pct={t.achievement_pct}/></td><td><button className="btn btn-small" onClick={() => void remove(t)}>Remove</button></td></tr>)}</tbody></table></div>}
      <p className="detail-note">Achieved values are calculated by the server from approved visits; edit a target by changing its number.</p></Card>
      : tab === 'plans' ? <div className="target-plan-grid">{PLANS.map(p => <Card key={p.name}><h2>{p.name}</h2><p>{p.note}</p><p><b>{metrics.data?.find(m => m.metric === p.metric)?.label || p.metric}</b> · {p.target.toLocaleString('en-IN')} a month</p><button className="btn btn-primary" onClick={() => setDraft({ metric: p.metric, target: p.target })}>Use this plan</button></Card>)}</div>
      : <Card><h2>Available metric types</h2><LoadState {...metrics}/>
        {metrics.data && <div className="table-scroll"><table><thead><tr><th>METRIC</th><th>UNIT</th><th>CODE</th></tr></thead><tbody>{metrics.data.map(m => <tr key={m.metric}><td>{m.label}</td><td>{m.is_money ? 'Rupees' : m.unit || '—'}</td><td>{m.metric}</td></tr>)}</tbody></table></div>}</Card>}
    {draft && <AssignDialog ctx={ctx} month={month} metrics={metrics.data || []} draft={draft} onClose={() => setDraft(null)} onSaved={t => { targets.setData(l => l ? [...l, t] : [t]); setTab('assignments') }}/>}
  </>
}

function AssignDialog({ ctx, month, metrics, draft, onClose, onSaved }: { ctx: Ctx; month: string; metrics: ApiMetric[]; draft: { metric: string; target: number }; onClose: () => void; onSaved: (t: ApiTarget) => void }) {
  const [busy, setBusy] = useState(false)
  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const f = new FormData(event.currentTarget)
    setBusy(true)
    try {
      const saved = await api<ApiTarget>('/admin/targets', { method: 'POST', body: { employee_id: Number(f.get('employee')), metric: f.get('metric'), period: f.get('month'), target: Number(f.get('target')), label: String(f.get('label') || '').trim() || null } })
      if (saved.period === month) onSaved(saved)
      ctx.notify(`Target assigned to ${saved.employee.name}.`); onClose()
    } catch (e) { ctx.fail(e) } finally { setBusy(false) }
  }
  return <DialogFrame title="Assign target" description="Set the employee, metric, month and target value." onClose={onClose}>
    <form className="dialog-form" onSubmit={submit}>
      <label>Metric<select className="control" name="metric" defaultValue={draft.metric}>{metrics.map(m => <option key={m.metric} value={m.metric}>{m.label}</option>)}</select></label>
      <label>Employee<select className="control" name="employee" required>{ctx.staff.filter(e => e.status === 'active').map(e => <option key={e.id} value={e.id}>{e.name} ({e.code})</option>)}</select></label>
      <label>Month<input className="control" name="month" type="month" defaultValue={month} required/></label>
      <label>Target value<input className="control" name="target" type="number" min="1" step="any" defaultValue={draft.target} required/></label>
      <label>Label (optional)<input className="control" name="label" placeholder="Shown instead of the metric name"/></label>
      <button className="btn btn-primary" disabled={busy}>Save target</button>
    </form>
  </DialogFrame>
}

// ---------------------------------------------------------------- performance

type Row = { key: string; name: string; team: string; lead: string; people: number; attendance: number | null; submitted: number; approved: number; rejected: number; achievement: number | null }

export function PerformancePage({ ctx }: { ctx: Ctx }) {
  const [month, setMonth] = useState(thisMonth())
  const [tab, setTab] = useState('team')
  const { from, to } = monthRange(month)
  const summary = useLoad(() => api<{ items: ApiAttendanceRow[] }>(`/admin/attendance/summary?month=${month}`), [month])
  const targets = useLoad(() => api<ApiTarget[]>(`/admin/targets?period=${month}`), [month])
  const visits = useLoad(() => api<ApiVisit[]>(`/admin/visits?from=${from}&to=${to}&limit=2000`), [month])
  const loading = summary.loading || targets.loading || visits.loading
  const error = summary.error || targets.error || visits.error

  const people: Row[] = ctx.staff.filter(e => e.status === 'active').map(e => {
    const att = summary.data?.items.find(i => i.employee.id === e.id)
    const tg = (targets.data || []).filter(t => t.employee_id === e.id)
    const vs = (visits.data || []).filter(v => v.employee.id === e.id)
    return { key: String(e.id), name: e.name, team: e.team?.name || 'No team', lead: e.role === 'team_lead' ? e.name : e.lead?.name || 'No lead', people: 1,
      attendance: att ? att.attendance_pct : null, submitted: vs.length, approved: vs.filter(v => v.status === 'approved').length, rejected: vs.filter(v => v.status === 'rejected').length,
      achievement: tg.length ? tg.reduce((n, t) => n + t.achievement_pct, 0) / tg.length : null }
  })
  const avg = (xs: (number | null)[]) => { const v = xs.filter((x): x is number => x !== null); return v.length ? v.reduce((a, b) => a + b, 0) / v.length : null }
  const group = (by: 'team' | 'lead'): Row[] => Object.values(people.reduce<Record<string, Row[]>>((acc, r) => { (acc[r[by]] ||= []).push(r); return acc }, {})).map(rs => ({
    key: rs[0][by], name: rs[0][by], team: by === 'team' ? rs[0].team : [...new Set(rs.map(r => r.team))].join(', '), lead: by === 'lead' ? rs[0].lead : [...new Set(rs.map(r => r.lead))].join(', '), people: rs.length,
    attendance: avg(rs.map(r => r.attendance)), submitted: rs.reduce((n, r) => n + r.submitted, 0), approved: rs.reduce((n, r) => n + r.approved, 0), rejected: rs.reduce((n, r) => n + r.rejected, 0), achievement: avg(rs.map(r => r.achievement)) }))
  const rows = (tab === 'employee' ? people : group(tab === 'team' ? 'team' : 'lead')).filter(r => `${r.name} ${r.team} ${r.lead}`.toLowerCase().includes(ctx.query.toLowerCase()))
  const teams = group('team')
  const pct = (v: number | null) => v === null ? '—' : `${Math.round(v)}%`
  const decided = people.reduce((n, r) => n + r.approved + r.rejected, 0)
  const headers = [tab === 'employee' ? 'Employee' : tab === 'team' ? 'Team' : 'Team Lead', 'Team', 'Team Lead', 'People', 'Attendance', 'Visits submitted', 'Approved', 'Rejected', 'Target achievement']
  const cells = (r: Row) => [r.name, r.team, r.lead, r.people, pct(r.attendance), r.submitted, r.approved, r.rejected, pct(r.achievement)]
  return <>
    <PageHeading title="Performance" subtitle="Employee-wise, Team Lead-wise and team-wise views" action="Export" onAction={() => downloadCsv(`performance-${tab}-${month}.csv`, headers, rows.map(cells))}>
      <input className="control" aria-label="Performance month" type="month" value={month} onChange={e => e.target.value && setMonth(e.target.value)}/>
    </PageHeading>
    <Tabs value={tab} onChange={setTab} items={[['team', 'By team'], ['lead', 'By Team Lead'], ['employee', 'By employee']]}/>
    <LoadState loading={loading} error={error} reload={() => { summary.reload(); targets.reload(); visits.reload() }}/>
    <div className="mini-stats">{[['Avg attendance', pct(avg(people.map(r => r.attendance)))], ['Visits submitted', String(people.reduce((n, r) => n + r.submitted, 0))], ['Visit approval rate', decided ? `${Math.round(people.reduce((n, r) => n + r.approved, 0) / decided * 100)}%` : '—'], ['Target achievement', pct(avg(people.map(r => r.achievement)))], ['People', String(people.length)]].map(([a, b]) => <Card key={a}><span>{a}</span><b>{b}</b></Card>)}</div>
    <div className="split-layout">
      <Card><h2>Target achievement by team · {monthName(month)}</h2><BarList rows={teams.filter(t => t.achievement !== null).map(t => ({ label: t.name, value: t.achievement || 0 }))} empty="No targets assigned this month."/></Card>
      <Card><h2>Visit approval rate by team</h2><BarList rows={teams.filter(t => t.approved + t.rejected > 0).map(t => ({ label: t.name, value: t.approved / (t.approved + t.rejected) * 100 }))} empty="No decided visits this month."/></Card>
    </div>
    <Card className="module-card"><div className="table-scroll"><table><thead><tr>{headers.map((h, i) => <th key={i}>{h.toUpperCase()}</th>)}</tr></thead><tbody>{rows.map(r => <tr key={r.key}>{cells(r).map((c, i) => <td key={i}>{c}</td>)}</tr>)}</tbody></table></div>
      {visits.data && visits.data.length >= 2000 && <p className="detail-note">This month has more than 2,000 visits; counts include the latest 2,000.</p>}</Card>
  </>
}
