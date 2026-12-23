import { useState, type FormEvent } from 'react'
import { Plus, Search } from 'lucide-react'
import { api, type ApiEmployee, type ApiStructure, type ApiTarget, type ApiTeam } from '@mets/api-client'
import { Card, DialogFrame, PageHeading, Pill, WORK_DAYS, fmtDate, scheduleLabel, thisMonth, useLoad } from '@mets/ui'
import { type Ctx } from '../../layouts/context'

const BLOOD_GROUPS = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-']
const clean = (v: FormDataEntryValue | null) => { const s = String(v ?? '').trim(); return s === '' ? null : s }

// ---------------------------------------------------------------- employees

export function EmployeesPage({ ctx }: { ctx: Ctx }) {
  const [role, setRole] = useState('')
  const [teamId, setTeamId] = useState('')
  const [status, setStatus] = useState('')
  const [face, setFace] = useState('')
  const [adding, setAdding] = useState(false)
  const [openId, setOpenId] = useState<number | null>(null)
  const [selectedId, setSelectedId] = useState<number | null>(null)
  const q = ctx.query.toLowerCase()
  const rows = ctx.staff.filter(e => `${e.name} ${e.code} ${e.email || ''} ${e.phone || ''} ${e.team?.name || ''}`.toLowerCase().includes(q)
    && (!role || e.role === role) && (!teamId || String(e.team?.id) === teamId) && (!status || e.status === status) && (!face || String(e.face_enrolled) === face))
  const open = ctx.staff.find(e => e.id === openId) || null
  return <>
    <PageHeading title="Employees" subtitle="Create, update, deactivate and assign teams" action="Add employee" onAction={() => setAdding(true)}/>
    <div className="toolbar">
      <div className="module-search"><Search size={16}/><input placeholder="Search name, employee ID, phone..." value={ctx.query} onChange={e => ctx.setQuery(e.target.value)}/></div>
      <select className="control" value={role} onChange={e => setRole(e.target.value)}><option value="">All roles</option><option value="executive">Market Executive</option><option value="team_lead">Team Lead</option></select>
      <select className="control" value={teamId} onChange={e => setTeamId(e.target.value)}><option value="">All teams</option>{ctx.teams.map(t => <option key={t.id} value={t.id}>{t.name}</option>)}</select>
      <select className="control" value={status} onChange={e => setStatus(e.target.value)}><option value="">All status</option><option value="active">Active</option><option value="inactive">Inactive</option></select>
      <select className="control" value={face} onChange={e => setFace(e.target.value)}><option value="">Face: any</option><option value="true">Enrolled</option><option value="false">Not enrolled</option></select>
    </div>
    <Card className="module-card"><div className="table-scroll"><table><thead><tr><th>EMPLOYEE</th><th>ID</th><th>ROLE</th><th>TEAM / TERRITORY</th><th>REPORTS TO</th><th>PHONE</th><th>ALTERNATE</th><th>BLOOD GROUP</th><th>JOINED</th><th>FACE PROFILE</th><th>STATUS</th><th/></tr></thead>
      <tbody>{rows.map(e => <tr key={e.id} onClick={() => setSelectedId(e.id)} className={selectedId === e.id ? 'selected-row' : ''}>
        <td><b>{e.name}</b></td><td>{e.code}</td><td>{e.role_label}</td><td>{[e.team?.name, e.territory].filter(Boolean).join(' · ') || '—'}</td><td>{e.lead?.name || '—'}</td><td>{e.phone || '—'}</td><td>{e.alternate_phone || '—'}</td><td>{e.blood_group || '—'}</td><td>{fmtDate(e.joined_on)}</td>
        <td>{e.face_enrolled ? <Pill tone="green">Enrolled</Pill> : <Pill tone="gray">Not enrolled</Pill>}</td><td><Pill tone={e.status === 'active' ? 'green' : 'gray'}>{e.status === 'active' ? 'Active' : 'Inactive'}</Pill></td>
        <td><button className="btn btn-small" onClick={ev => { ev.stopPropagation(); setOpenId(e.id) }}>Open</button></td></tr>)}</tbody></table></div>
      <div className="table-footer">Showing {rows.length} of {ctx.staff.length} employees</div>
      {!ctx.staff.length && <p className="load-note">No employees yet. Use Add employee to create the first one.</p>}
    </Card>
    <div className="detail-note">The face profile column shows only whether a reference photo is on file, never the photo itself.</div>
    {adding && <EmployeeDialog ctx={ctx} onClose={() => setAdding(false)}/>}
    {open && <EmployeeDetail ctx={ctx} employee={open} onClose={() => setOpenId(null)}/>}
  </>
}

function EmployeeDialog({ ctx, onClose }: { ctx: Ctx; onClose: () => void }) {
  const structures = useLoad(() => api<ApiStructure[]>('/admin/salary-structures'), [])
  const [busy, setBusy] = useState(false)
  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const f = new FormData(event.currentTarget)
    const body = {
      code: clean(f.get('code')), name: clean(f.get('name')), email: clean(f.get('email')), phone: clean(f.get('phone')),
      alternate_phone: clean(f.get('alternatePhone')), blood_group: clean(f.get('bloodGroup')), role: clean(f.get('role')),
      team_id: clean(f.get('team')) ? Number(f.get('team')) : null, territory: clean(f.get('territory')), joined_on: clean(f.get('joined')),
      password: String(f.get('password')), salary_structure_id: clean(f.get('structure')) ? Number(f.get('structure')) : null,
    }
    setBusy(true)
    try {
      const created = await api<ApiEmployee>('/admin/employees', { method: 'POST', body })
      await ctx.reloadPeople()
      ctx.notify(`${created.name} was added. They sign in with ${created.code} and the temporary password.`)
      onClose()
    } catch (e) { ctx.fail(e) } finally { setBusy(false) }
  }
  return <DialogFrame title="Add employee" description="Create the employee's account and assign their role and team." onClose={onClose}>
    <form className="dialog-form" onSubmit={submit}>
      <div className="dialog-fields">
        <label>Full name<input className="control" name="name" placeholder="e.g. Kavya Patel" autoFocus required/></label>
        <label>Employee ID (used to sign in)<input className="control" name="code" placeholder="e.g. EMP-1200" pattern={'[A-Za-z0-9\\-]{2,30}'} title="Letters, numbers and dashes" required/></label>
        <label>Work email<input className="control" name="email" type="email" placeholder="name@company.com"/></label>
        <label>Phone number<input className="control" name="phone" type="tel" placeholder="+91 98765 43210"/></label>
        <label>Alternate number<input className="control" name="alternatePhone" type="tel" placeholder="+91 98765 43210"/></label>
        <label>Blood group<select className="control" name="bloodGroup" defaultValue=""><option value="">Select blood group</option>{BLOOD_GROUPS.map(g => <option key={g}>{g}</option>)}</select></label>
        <label>Role<select className="control" name="role" defaultValue="executive"><option value="executive">Market Executive</option><option value="team_lead">Team Lead</option></select></label>
        <label>Team<select className="control" name="team" defaultValue={ctx.teams[0]?.id ?? ''}><option value="">No team yet</option>{ctx.teams.map(t => <option key={t.id} value={t.id}>{t.name}</option>)}</select></label>
        <label>Territory<input className="control" name="territory" placeholder="e.g. Zone 3"/></label>
        <label>Joined on (today if blank)<input className="control" name="joined" type="date"/></label>
        <label>Salary structure<select className="control" name="structure" defaultValue=""><option value="">Not assigned</option>{(structures.data || []).map(s => <option key={s.id} value={s.id}>{s.name}</option>)}</select></label>
        <label>Temporary password<input className="control" name="password" type="password" minLength={8} autoComplete="new-password" placeholder="At least 8 characters" required/></label>
      </div>
      <div className="dialog-actions"><button className="btn" type="button" onClick={onClose}>Cancel</button><button className="btn btn-primary" type="submit" disabled={busy}><Plus size={15}/>{busy ? 'Creating…' : 'Create employee'}</button></div>
    </form>
  </DialogFrame>
}

function EmployeeDetail({ ctx, employee: e, onClose }: { ctx: Ctx; employee: ApiEmployee; onClose: () => void }) {
  const month = thisMonth()
  const attendance = useLoad(() => api<{ totals: Record<string, number> }>(`/admin/attendance/employees/${e.id}?month=${month}`), [e.id])
  const targets = useLoad(() => api<ApiTarget[]>(`/admin/targets?period=${month}&employee_id=${e.id}`), [e.id])
  const [teamId, setTeamId] = useState(String(e.team?.id ?? ''))
  const [password, setPassword] = useState('')
  const [busy, setBusy] = useState(false)
  const run = async (label: string, work: () => Promise<unknown>) => {
    setBusy(true)
    try { await work(); await ctx.reloadPeople(); ctx.notify(label) } catch (err) { ctx.fail(err) } finally { setBusy(false) }
  }
  const t = attendance.data?.totals
  const achievement = targets.data?.length ? Math.round(targets.data.reduce((n, x) => n + x.achievement_pct, 0) / targets.data.length) : null
  return <DialogFrame title={e.name} description={`${e.code} · ${e.role_label}`} onClose={onClose}>
    <div className="employee-detail-grid">
      <div><span>Team / territory</span><b>{[e.team?.name, e.territory].filter(Boolean).join(' · ') || '—'}</b></div>
      <div><span>Reports to</span><b>{e.lead?.name || '—'}</b></div>
      <div><span>Employment status</span><b>{e.status === 'active' ? 'Active' : 'Inactive'}</b></div>
      <div><span>Joined</span><b>{fmtDate(e.joined_on)}</b></div>
      <div><span>Face profile</span><b>{e.face_enrolled ? 'Enrolled' : 'Not enrolled'}</b></div>
      <div><span>Email</span><b>{e.email || 'Not provided'}</b></div>
      <div><span>Phone</span><b>{e.phone || 'Not provided'}</b></div>
      <div><span>Alternate phone</span><b>{e.alternate_phone || 'Not provided'}</b></div>
      <div><span>Blood group</span><b>{e.blood_group || 'Not provided'}</b></div>
      <div><span>Bank account</span><b>{e.bank_account_last4 ? `Ending ${e.bank_account_last4}` : 'Not provided'}</b></div>
      <div><span>Attendance this month</span><b>{t ? `${t.present + t.late} present · ${t.late} late · ${t.leave} leave · ${t.absent} absent` : attendance.error || 'Loading…'}</b></div>
      <div><span>Target achievement this month</span><b>{targets.loading ? 'Loading…' : achievement === null ? 'No target assigned' : `${achievement}%`}</b></div>
    </div>
    <div className="inline-form">
      <label>Team<select className="control" value={teamId} onChange={ev => setTeamId(ev.target.value)}><option value="">No team</option>{ctx.teams.map(x => <option key={x.id} value={x.id}>{x.name}</option>)}</select></label>
      <button className="btn" disabled={busy || teamId === String(e.team?.id ?? '')} onClick={() => run(`${e.name} moved team.`, () => api(`/admin/employees/${e.id}`, { method: 'PATCH', body: { team_id: teamId ? Number(teamId) : null } }))}>Move team</button>
      <button className="btn" disabled={busy} onClick={() => run(e.status === 'active' ? `${e.name} was deactivated.` : `${e.name} was reactivated.`, () => api(`/admin/employees/${e.id}`, { method: 'PATCH', body: { status: e.status === 'active' ? 'inactive' : 'active' } }))}>{e.status === 'active' ? 'Deactivate' : 'Reactivate'}</button>
    </div>
    <div className="inline-form">
      <label>Face reference photo<input type="file" accept="image/jpeg,image/png" disabled={busy} onChange={ev => { const file = ev.target.files?.[0]; if (!file) return; const form = new FormData(); form.append('photo', file); void run('Face reference photo saved.', () => api(`/admin/employees/${e.id}/face-enrollment`, { method: 'POST', body: form })) }}/></label>
      <label>New password<input className="control" type="password" minLength={8} autoComplete="new-password" placeholder="At least 8 characters" value={password} onChange={ev => setPassword(ev.target.value)}/></label>
      <button className="btn" disabled={busy || password.length < 8} onClick={() => run(`Password reset. ${e.name} is signed out on all devices.`, async () => { await api(`/admin/employees/${e.id}/reset-password`, { method: 'POST', body: { new_password: password } }); setPassword('') })}>Reset password</button>
    </div>
    <button className="btn" onClick={onClose}>Close</button>
  </DialogFrame>
}

// ---------------------------------------------------------------- teams

export function TeamsPage({ ctx }: { ctx: Ctx }) {
  const [selectedId, setSelectedId] = useState<number | null>(null)
  const [dialog, setDialog] = useState<'new' | ApiTeam | null>(null)
  const q = ctx.query.toLowerCase()
  const rows = ctx.teams.filter(t => `${t.name} ${t.lead?.name || ''} ${t.territories}`.toLowerCase().includes(q))
  const team = ctx.teams.find(t => t.id === selectedId) || rows[0]
  const members = team ? ctx.staff.filter(e => e.team?.id === team.id && e.id !== team.lead?.id && e.status === 'active') : []
  const toggle = async (t: ApiTeam) => {
    try { await api(`/admin/teams/${t.id}`, { method: 'PATCH', body: { status: t.status === 'active' ? 'inactive' : 'active' } }); await ctx.reloadPeople(); ctx.notify(`${t.name} is now ${t.status === 'active' ? 'inactive' : 'active'}.`) } catch (e) { ctx.fail(e) }
  }
  return <>
    <PageHeading title="Teams & Territories" subtitle="Teams, Team Leads, members, territories and work schedules" action="Create team" onAction={() => setDialog('new')}/>
    <div className="split-layout">
      <Card className="module-card"><div className="table-scroll"><table><thead><tr><th>TEAM</th><th>TEAM LEAD</th><th>MEMBERS</th><th>TERRITORIES</th><th>SCHEDULE</th><th>STATUS</th></tr></thead>
        <tbody>{rows.map(t => <tr key={t.id} onClick={() => setSelectedId(t.id)} className={team?.id === t.id ? 'selected-row' : ''}><td><b>{t.name}</b></td><td>{t.lead?.name || '—'}</td><td>{t.members}</td><td>{t.territories || '—'}</td><td>{scheduleLabel(t)}</td><td><Pill tone={t.status !== 'active' ? 'gray' : t.lead ? 'green' : 'amber'}>{t.status !== 'active' ? 'Inactive' : t.lead ? 'Active' : 'No lead'}</Pill></td></tr>)}</tbody></table></div>
        {!ctx.teams.length && <p className="load-note">No teams yet. Use Create team to add one.</p>}</Card>
      <Card>{team ? <>
        <h2>{team.name}</h2>
        <p><b>Team Lead · {team.lead?.name || 'Unassigned'}</b><br/>{team.members} members · {team.territories || 'No territory'}</p>
        <p>{scheduleLabel(team)} · {team.daily_visit_target} visits a day each</p>
        <p>{members.slice(0, 8).map(m => <span key={m.id}>{m.name}{m.territory ? ` · ${m.territory}` : ''}<br/></span>)}{members.length > 8 && `+ ${members.length - 8} more`}{!members.length && 'No members yet.'}</p>
        <div className="inline-form"><button className="btn" onClick={() => setDialog(team)}>Edit team</button><button className="btn" onClick={() => void toggle(team)}>{team.status === 'active' ? 'Deactivate' : 'Reactivate'}</button><button className="btn" onClick={() => ctx.go('Employees')}>Add member</button></div>
        <div className="detail-note">Team Leads only see their assigned teams; reassignment changes access immediately. Move people between teams from Employees.</div>
      </> : <p>No teams yet.</p>}</Card>
    </div>
    {dialog && <TeamDialog ctx={ctx} team={dialog === 'new' ? null : dialog} onClose={() => setDialog(null)}/>}
  </>
}

function TeamDialog({ ctx, team, onClose }: { ctx: Ctx; team: ApiTeam | null; onClose: () => void }) {
  const leads = ctx.staff.filter(e => e.role === 'team_lead' && e.status === 'active')
  const [busy, setBusy] = useState(false)
  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const f = new FormData(event.currentTarget)
    const body = { name: clean(f.get('name')), lead_id: clean(f.get('lead')) ? Number(f.get('lead')) : null, territories: String(f.get('territories') || '').trim(), shift_start: String(f.get('start')), shift_end: String(f.get('end')), work_days: String(f.get('days')), daily_visit_target: Number(f.get('target')) }
    setBusy(true)
    try {
      await api(team ? `/admin/teams/${team.id}` : '/admin/teams', { method: team ? 'PATCH' : 'POST', body })
      await ctx.reloadPeople(); ctx.notify(team ? `${body.name} was updated.` : `${body.name} was created.`); onClose()
    } catch (e) { ctx.fail(e) } finally { setBusy(false) }
  }
  return <DialogFrame title={team ? `Edit ${team.name}` : 'Create team'} description="Set up a team, assign a Team Lead, and define its territory and schedule." onClose={onClose}>
    <form className="dialog-form" onSubmit={submit}>
      <div className="dialog-fields">
        <label>Team name<input className="control" name="name" defaultValue={team?.name} placeholder="e.g. Chennai Central" autoFocus required/></label>
        <label>Team Lead<select className="control" name="lead" defaultValue={team?.lead?.id ?? ''}><option value="">Unassigned</option>{leads.map(l => <option key={l.id} value={l.id}>{l.name} ({l.code})</option>)}</select></label>
        <label>Territory / zones<input className="control" name="territories" defaultValue={team?.territories} placeholder="e.g. Zones 1–4"/></label>
        <label>Work days<select className="control" name="days" defaultValue={team?.work_days ?? '1,2,3,4,5,6'}>{WORK_DAYS.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></label>
        <label>Shift starts<input className="control" name="start" type="time" defaultValue={team?.shift_start ?? '09:30'} required/></label>
        <label>Shift ends<input className="control" name="end" type="time" defaultValue={team?.shift_end ?? '18:30'} required/></label>
        <label>Daily visit target per person<input className="control" name="target" type="number" min={0} max={100} defaultValue={team?.daily_visit_target ?? 6} required/></label>
      </div>
      <div className="dialog-actions"><button className="btn" type="button" onClick={onClose}>Cancel</button><button className="btn btn-primary" type="submit" disabled={busy}><Plus size={15}/>{team ? 'Save team' : 'Create team'}</button></div>
    </form>
  </DialogFrame>
}
