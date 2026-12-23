import { useState, type FormEvent } from 'react'
import { X } from 'lucide-react'
import { api, type ApiComponent, type ApiDeduction, type ApiPayrollLine, type ApiRule, type ApiStructure } from '@mets/api-client'
import { Card, DialogFrame, EditableNumber, EditableText, LoadState, PageHeading, Pill, Tabs, currency, downloadCsv, fmtDate, lastMonth, monthName, plural, todayIso, useLoad } from '@mets/ui'
import { type Ctx } from '../../layouts/context'

const RULE_LABEL: Record<ApiComponent['calculation'], string> = { base: 'Fixed monthly salary from the structure', fixed: 'Fixed amount every month', attendance_threshold: 'Paid when attendance meets the threshold', achievement_slab: 'From the incentive slabs' }

// ---------------------------------------------------------------- salary and incentives

export function SalaryPage({ ctx }: { ctx: Ctx }) {
  const [tab, setTab] = useState('structures')
  const [creating, setCreating] = useState(false)
  const [addingComponent, setAddingComponent] = useState(false)
  const structures = useLoad(() => api<ApiStructure[]>('/admin/salary-structures'), [])
  const components = useLoad(() => api<ApiComponent[]>('/admin/salary-components'), [])
  const rules = useLoad(() => api<ApiRule[]>('/admin/incentive-rules'), [])
  const deductions = useLoad(() => api<ApiDeduction[]>('/admin/deduction-policies'), [])

  // Saves one row and puts the server's copy back in the list.
  function saver<T extends { id: number }>(path: string, state: { setData: (f: (l: T[] | null) => T[] | null) => void; reload: () => void }) {
    return async (row: T) => {
      try { const saved = await api<T>(`/admin/${path}/${row.id}`, { method: 'PUT', body: row }); state.setData(l => l && l.map(x => x.id === row.id ? saved : x)); ctx.notify('Saved.') } catch (e) { ctx.fail(e); state.reload() }
    }
  }
  function remover<T extends { id: number }>(path: string, state: { setData: (f: (l: T[] | null) => T[] | null) => void }) {
    return async (row: T) => {
      try { await api(`/admin/${path}/${row.id}`, { method: 'DELETE' }); state.setData(l => l && l.filter(x => x.id !== row.id)); ctx.notify('Removed.') } catch (e) { ctx.fail(e) }
    }
  }
  function adder<T extends { id: number }>(path: string, body: Record<string, unknown>, state: { setData: (f: (l: T[] | null) => T[] | null) => void }) {
    return async () => {
      try { const row = await api<T>(`/admin/${path}`, { method: 'POST', body }); state.setData(l => l ? [...l, row] : [row]) } catch (e) { ctx.fail(e) }
    }
  }
  const saveStructure = saver<ApiStructure>('salary-structures', structures)
  const saveComponent = saver<ApiComponent>('salary-components', components)
  const saveRule = saver<ApiRule>('incentive-rules', rules)
  const saveDeduction = saver<ApiDeduction>('deduction-policies', deductions)
  const assign = async (employeeId: number, structureId: string) => {
    try { await api(`/admin/employees/${employeeId}`, { method: 'PATCH', body: { salary_structure_id: structureId ? Number(structureId) : null } }); await ctx.reloadPeople(); ctx.notify('Salary structure assigned.') } catch (e) { ctx.fail(e) }
  }

  return <>
    <PageHeading title="Salary & Incentives" subtitle="The rules payroll uses. Changes apply the next time payroll is calculated." action="New structure" onAction={() => setCreating(true)}/>
    <Tabs value={tab} onChange={setTab} items={[['structures', 'Structures'], ['components', 'Components'], ['rules', 'Incentive rules'], ['deductions', 'Deduction policies'], ['assignment', 'Employee assignment']]}/>
    {tab === 'structures' ? <Card><h2>Salary structures</h2><LoadState {...structures} empty={!structures.data?.length && 'No salary structures yet. Use New structure.'}/>
      {!!structures.data?.length && <div className="table-scroll"><table><thead><tr><th>STRUCTURE</th><th>CODE</th><th>VERSION</th><th>EFFECTIVE</th><th>FIXED MONTHLY (₹)</th><th>EMPLOYEES</th><th/></tr></thead>
        <tbody>{structures.data.map(s => <tr key={s.id}><td><EditableText value={s.name} onSave={name => void saveStructure({ ...s, name })}/></td><td>{s.code}</td><td>v{s.version}</td><td>{fmtDate(s.effective_from)}</td><td><EditableNumber value={s.fixed_amount} onSave={v => v !== null && v >= 0 && void saveStructure({ ...s, fixed_amount: v })}/></td><td>{ctx.staff.filter(e => e.salary_structure_id === s.id).length}</td><td><button className="icon-remove" title="Remove structure" aria-label={`Remove ${s.name}`} onClick={() => void remover<ApiStructure>('salary-structures', structures)(s)}><X size={15} strokeWidth={2.2}/></button></td></tr>)}</tbody></table></div>}
      <p>Fixed monthly salary is the base before attendance and achievement rules are applied. A structure still assigned to someone can't be removed.</p></Card>
    : tab === 'components' ? <Card><h2>Salary components</h2><LoadState {...components} empty={!components.data?.length && 'No components yet. Attendance bonuses and incentive slabs are only paid through a component, so add them here.'}/>
      {!!components.data?.length && <div className="table-scroll"><table><thead><tr><th>COMPONENT</th><th>TYPE</th><th>RULE</th><th>THRESHOLD %</th><th>AMOUNT (₹)</th><th>ENABLED</th><th/></tr></thead>
        <tbody>{components.data.map(c => <tr key={c.id}><td>{c.name}</td><td>{c.kind === 'earning' ? 'Earning' : 'Deduction'}</td><td>{RULE_LABEL[c.calculation]}</td>
          <td>{c.calculation === 'attendance_threshold' ? <EditableNumber compact value={c.threshold} onSave={v => void saveComponent({ ...c, threshold: v })} allowEmpty/> : '—'}</td>
          <td>{c.calculation === 'fixed' || c.calculation === 'attendance_threshold' ? <EditableNumber compact value={c.amount} onSave={v => v !== null && void saveComponent({ ...c, amount: v })}/> : 'From structure / slabs'}</td>
          <td><input type="checkbox" checked={c.enabled} onChange={e => void saveComponent({ ...c, enabled: e.target.checked })}/></td><td><button className="icon-remove" title="Remove component" aria-label={`Remove ${c.name}`} onClick={() => void remover<ApiComponent>('salary-components', components)(c)}><X size={15} strokeWidth={2.2}/></button></td></tr>)}</tbody></table></div>}
      <button className="btn" onClick={() => setAddingComponent(true)}>+ Add component</button>
      <div className="detail-note">Changes are saved as soon as you leave a field.</div></Card>
    : tab === 'rules' ? <Card><h2>Achievement incentive slabs</h2><LoadState {...rules}/>
      {!!rules.data?.length && <div className="table-scroll"><table><thead><tr><th>FROM %</th><th>TO %</th><th>INCENTIVE (₹)</th><th>MIN ATTENDANCE %</th><th/></tr></thead>
        <tbody>{rules.data.map(r => <tr key={r.id}><td><EditableNumber value={r.min_achievement} onSave={v => v !== null && void saveRule({ ...r, min_achievement: v })}/></td><td><EditableNumber value={r.max_achievement} allowEmpty placeholder="No limit" onSave={v => void saveRule({ ...r, max_achievement: v })}/></td><td><EditableNumber value={r.payout} onSave={v => v !== null && void saveRule({ ...r, payout: v })}/></td><td><EditableNumber value={r.min_attendance} onSave={v => v !== null && void saveRule({ ...r, min_attendance: v })}/></td><td><button className="icon-remove" title="Remove slab" aria-label="Remove this slab" onClick={() => void remover<ApiRule>('incentive-rules', rules)(r)}><X size={15} strokeWidth={2.2}/></button></td></tr>)}</tbody></table></div>}
      <button className="btn" onClick={adder<ApiRule>('incentive-rules', { min_achievement: 0, max_achievement: null, payout: 0, min_attendance: 0 }, rules)}>+ Add slab</button></Card>
    : tab === 'deductions' ? <Card><h2>Deduction policies</h2><LoadState {...deductions}/>
      {!!deductions.data?.length && <div className="table-scroll"><table><thead><tr><th>POLICY</th><th>METHOD</th><th>AMOUNT (₹)</th><th>ENABLED</th><th/></tr></thead>
        <tbody>{deductions.data.map(d => <tr key={d.id}><td><EditableText value={d.name} onSave={name => void saveDeduction({ ...d, name })}/></td><td><select className="control" value={d.mode} onChange={e => void saveDeduction({ ...d, mode: e.target.value as ApiDeduction['mode'] })}><option value="fixed">Fixed each month</option><option value="per_absence">Per absent day</option></select></td><td><EditableNumber value={d.amount} onSave={v => v !== null && void saveDeduction({ ...d, amount: v })}/></td><td><input type="checkbox" checked={d.enabled} onChange={e => void saveDeduction({ ...d, enabled: e.target.checked })}/></td><td><button className="icon-remove" title="Remove policy" aria-label={`Remove ${d.name}`} onClick={() => void remover<ApiDeduction>('deduction-policies', deductions)(d)}><X size={15} strokeWidth={2.2}/></button></td></tr>)}</tbody></table></div>}
      <button className="btn" onClick={adder<ApiDeduction>('deduction-policies', { name: 'New deduction', amount: 0, mode: 'fixed', enabled: false }, deductions)}>+ Add policy</button></Card>
    : <Card><h2>Assign salary structures to employees</h2>
      <div className="table-scroll"><table><thead><tr><th>EMPLOYEE</th><th>ROLE</th><th>STRUCTURE</th><th>FIXED SALARY</th></tr></thead>
        <tbody>{ctx.staff.filter(e => e.status === 'active').map(e => { const s = structures.data?.find(x => x.id === e.salary_structure_id); return <tr key={e.id}><td>{e.name}<br/><small>{e.code}</small></td><td>{e.role_label}</td><td><select className="control" value={e.salary_structure_id ?? ''} onChange={ev => void assign(e.id, ev.target.value)}><option value="">Not assigned</option>{(structures.data || []).map(x => <option value={x.id} key={x.id}>{x.name}</option>)}</select></td><td>{s ? currency(s.fixed_amount) : '—'}</td></tr> })}</tbody></table></div>
      <p className="detail-note">People without a structure are skipped when payroll is calculated.</p></Card>}
    {addingComponent && <ComponentDialog ctx={ctx} existing={components.data || []} onClose={() => setAddingComponent(false)} onSaved={c => components.setData(l => l ? [...l, c] : [c])}/>}
    {creating && <StructureDialog ctx={ctx} onClose={() => setCreating(false)} onSaved={s => { structures.setData(l => l ? [...l, s] : [s]); setTab('structures') }}/>}
  </>
}

function ComponentDialog({ ctx, existing, onClose, onSaved }: { ctx: Ctx; existing: ApiComponent[]; onClose: () => void; onSaved: (c: ApiComponent) => void }) {
  // Fixed salary and the incentive slabs may each be paid only once.
  const used = (rule: ApiComponent['calculation']) => existing.some(c => c.calculation === rule)
  const rules = (Object.keys(RULE_LABEL) as ApiComponent['calculation'][]).filter(r => !((r === 'base' || r === 'achievement_slab') && used(r)))
  const [rule, setRule] = useState(rules[0])
  const [busy, setBusy] = useState(false)
  const amount = rule === 'fixed' || rule === 'attendance_threshold'
  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const f = new FormData(event.currentTarget)
    setBusy(true)
    try {
      const c = await api<ApiComponent>('/admin/salary-components', { method: 'POST', body: { name: String(f.get('name')).trim(), kind: amount ? f.get('kind') : 'earning', calculation: rule, amount: amount ? Number(f.get('amount')) : 0, threshold: rule === 'attendance_threshold' ? Number(f.get('threshold')) : null, enabled: true } })
      onSaved(c); ctx.notify(`${c.name} was added.`); onClose()
    } catch (e) { ctx.fail(e) } finally { setBusy(false) }
  }
  return <DialogFrame title="Add salary component" description="One part of everyone's monthly salary, such as an allowance or a bonus." onClose={onClose}>
    <form className="dialog-form" onSubmit={submit}><div className="dialog-fields">
      <label>Component name<input className="control" name="name" required maxLength={120} autoFocus placeholder="e.g. Travel allowance"/></label>
      <label>How it is worked out<select className="control" name="rule" value={rule} onChange={e => setRule(e.target.value as ApiComponent['calculation'])}>{rules.map(r => <option key={r} value={r}>{RULE_LABEL[r]}</option>)}</select></label>
      {amount && <label>Type<select className="control" name="kind" defaultValue="earning"><option value="earning">Earning</option><option value="deduction">Deduction</option></select></label>}
      {amount && <label>Amount (₹)<input className="control" name="amount" type="number" min="0" step="1" required/></label>}
      {rule === 'attendance_threshold' && <label>Minimum attendance %<input className="control" name="threshold" type="number" min="0" max="100" defaultValue={90} required/></label>}
    </div><div className="dialog-actions"><button className="btn" type="button" onClick={onClose}>Cancel</button><button className="btn btn-primary" type="submit" disabled={busy}>{busy ? 'Adding…' : 'Add component'}</button></div></form>
  </DialogFrame>
}

function StructureDialog({ ctx, onClose, onSaved }: { ctx: Ctx; onClose: () => void; onSaved: (s: ApiStructure) => void }) {
  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault()
    const f = new FormData(event.currentTarget)
    const name = String(f.get('name')).trim()
    try {
      const s = await api<ApiStructure>('/admin/salary-structures', { method: 'POST', body: { name, code: String(f.get('code')).trim() || name.toUpperCase().replace(/[^A-Z0-9]+/g, '-').slice(0, 30), fixed_amount: Number(f.get('amount')), effective_from: f.get('effective') || null, version: 1 } })
      onSaved(s); ctx.notify(`${s.name} created.`); onClose()
    } catch (e) { ctx.fail(e) }
  }
  return <DialogFrame title="New salary structure" description="Create a salary structure and set its monthly fixed pay." onClose={onClose}>
    <form className="dialog-form" onSubmit={submit}><div className="dialog-fields">
      <label>Structure name<input className="control" name="name" required placeholder="e.g. Senior Executive"/></label>
      <label>Code (optional)<input className="control" name="code" maxLength={30} placeholder="e.g. SR-EXEC"/></label>
      <label>Fixed monthly salary (₹)<input className="control" name="amount" type="number" min="0" required/></label>
      <label>Effective from<input className="control" name="effective" type="date" defaultValue={todayIso()}/></label>
    </div><div className="dialog-actions"><button className="btn" type="button" onClick={onClose}>Cancel</button><button className="btn btn-primary" type="submit">Save structure</button></div></form>
  </DialogFrame>
}

// ---------------------------------------------------------------- payroll

export function PayrollPage({ ctx }: { ctx: Ctx }) {
  const [month, setMonth] = useState(lastMonth())
  const payroll = useLoad(() => api<{ items: ApiPayrollLine[]; total_net: number }>(`/admin/payroll/${month}`), [month])
  const [tab, setTab] = useState('all')
  const [selectedId, setSelectedId] = useState<number | null>(null)
  const [busy, setBusy] = useState('')
  const [adj, setAdj] = useState('')
  const [adjNote, setAdjNote] = useState('')
  const [holdReason, setHoldReason] = useState('')
  const [payRef, setPayRef] = useState('')
  const [payDate, setPayDate] = useState(todayIso())
  const [payMode, setPayMode] = useState('Bank transfer')
  const lines = payroll.data?.items || []
  const put = (l: ApiPayrollLine) => payroll.setData(d => d && { ...d, items: d.items.map(x => x.id === l.id ? { ...x, ...l } : x), total_net: d.items.reduce((n, x) => n + (x.id === l.id ? l.net : x.net), 0) })

  const batch = async (label: string, targets: ApiPayrollLine[], path: string, body?: unknown) => {
    if (!targets.length) return
    setBusy(label)
    let ok = 0
    const errors: string[] = []
    for (const l of targets) {
      try { put(await api<ApiPayrollLine>(`/admin/payroll/lines/${l.id}/${path}`, { method: 'POST', body })); ok++ } catch (e) { errors.push(`${l.employee.name}: ${e instanceof Error ? e.message : e}`) }
    }
    setBusy('')
    if (errors.length) ctx.fail(new Error(`${label}: ${ok} done, ${errors.length} failed. ${errors[0]}`)); else ctx.notify(`${label}: ${plural(ok, 'line')} done.`)
  }
  const calculate = async () => {
    setBusy('Calculating')
    try {
      const r = await api<{ calculated: number; locked: number; skipped: { code: string; reason: string }[] }>(`/admin/payroll/${month}/calculate`, { method: 'POST' })
      payroll.reload()
      ctx.notify(`${monthName(month)}: ${plural(r.calculated, 'line')} calculated${r.locked ? `, ${r.locked} already approved or paid left as they were` : ''}${r.skipped.length ? `, ${r.skipped.length} skipped (no salary structure: ${r.skipped.map(s => s.code).join(', ')})` : ''}.`)
    } catch (e) { ctx.fail(e) } finally { setBusy('') }
  }
  const toVerify = lines.filter(l => l.status === 'calculated')
  const toApprove = lines.filter(l => l.status === 'verified' && !l.held)
  const toPay = lines.filter(l => l.status === 'approved' && !l.held)
  const stage = !lines.length ? 0 : lines.every(l => l.status === 'paid') ? 4 : lines.every(l => l.held || l.status === 'approved' || l.status === 'paid') ? 3 : lines.every(l => l.held || l.status !== 'calculated') ? 2 : 1
  const filters: Record<string, (l: ApiPayrollLine) => boolean> = { all: () => true, exceptions: l => l.attendance_pct < 85, recommendations: l => !!l.lead_verification, held: l => l.held, adjustments: l => l.adjustment !== 0 }
  const visible = lines.filter(l => filters[tab](l) && `${l.employee.name} ${l.employee.code}`.toLowerCase().includes(ctx.query.toLowerCase()))
  const total = (k: 'fixed' | 'performance' | 'attendance_bonus' | 'deductions' | 'net') => lines.reduce((n, x) => n + x[k], 0)
  const line = lines.find(l => l.id === selectedId)
  const statusLabel = (l: ApiPayrollLine) => l.held ? 'Held' : l.status[0].toUpperCase() + l.status.slice(1)

  return <>
    <PageHeading title="Payroll" subtitle="Calculate → verify → approve → pay, with hold and adjustments" action={busy || 'Approve batch'} onAction={() => !busy && void batch('Approve batch', toApprove, 'approve')}>
      <input className="control" aria-label="Payroll month" type="month" value={month} onChange={e => { if (e.target.value) { setMonth(e.target.value); setSelectedId(null) } }}/>
    </PageHeading>
    <div className="workflow-steps"><span className={stage >= 1 ? 'step-done' : ''}>1 Calculated {stage >= 1 ? '✓' : ''}</span><span className={stage >= 2 ? 'step-done' : ''}>2 Verified {stage >= 2 ? '✓' : ''}</span><b className={stage >= 3 ? 'step-done' : ''}>3 Admin approval {stage >= 3 ? '✓' : ''}</b><span className={stage >= 4 ? 'step-done' : ''}>4 Payment recorded {stage >= 4 ? '✓' : ''}</span></div>
    <div className="toolbar">
      <button className="btn btn-primary" disabled={!!busy} onClick={() => void calculate()}>{lines.length ? 'Recalculate' : 'Calculate payroll'}</button>
      <button className="btn" disabled={!!busy || !toVerify.length} onClick={() => void batch('Verify', toVerify, 'verify')}>Verify ({toVerify.length})</button>
      <button className="btn" disabled={!!busy || !toApprove.length} onClick={() => void batch('Approve batch', toApprove, 'approve')}>Approve batch ({toApprove.length})</button>
      <button className="btn" onClick={() => downloadCsv(`payroll-${month}.csv`, ['Employee', 'Code', 'Paid days', 'Working days', 'Attendance %', 'Target %', 'Fixed', 'Performance', 'Attendance bonus', 'Deductions', 'Adjustment', 'Net', 'Status', 'Payment ref'], lines.map(l => [l.employee.name, l.employee.code, l.paid_days, l.working_days, l.attendance_pct, l.target_pct, l.fixed, l.performance, l.attendance_bonus, l.deductions, l.adjustment, l.net, statusLabel(l), l.payment_ref]))} disabled={!lines.length}>Export CSV</button>
      {busy && <span className="detail-note">{busy}…</span>}
    </div>
    <div className="mini-stats">{[['Employees', String(lines.length)], ['Fixed earnings', currency(total('fixed'))], ['Incentives', currency(total('performance') + total('attendance_bonus'))], ['Deductions', currency(total('deductions'))], ['Net payable', currency(total('net'))], ['Held', String(lines.filter(l => l.held).length)]].map(([a, b]) => <Card key={a}><span>{a}</span><b>{b}</b></Card>)}</div>
    <Tabs value={tab} onChange={setTab} items={[['all', 'All records'], ['exceptions', `Attendance under 85% (${lines.filter(filters.exceptions).length})`], ['recommendations', `TL recommendations (${lines.filter(filters.recommendations).length})`], ['held', `Held (${lines.filter(filters.held).length})`], ['adjustments', `Adjustments (${lines.filter(filters.adjustments).length})`]]}/>
    <div className="split-layout">
      <Card className="module-card"><LoadState {...payroll} empty={!lines.length && `No payroll for ${monthName(month)} yet. Select Calculate payroll.`}/>
        {visible.length > 0 && <div className="table-scroll"><table><thead><tr><th>EMPLOYEE</th><th>ATTENDANCE</th><th>TARGET</th><th>FIXED</th><th>INCENTIVES</th><th>DEDUCTIONS</th><th>NET</th><th>TL VERIFICATION</th><th>STATUS</th><th>ACTIONS</th></tr></thead>
          <tbody>{visible.map(l => <tr key={l.id} className={selectedId === l.id ? 'selected-row' : ''} onClick={() => setSelectedId(l.id)}><td>{l.employee.name}</td><td>{l.attendance_pct}%</td><td>{l.target_pct}%</td><td>{currency(l.fixed)}</td><td>{currency(l.performance + l.attendance_bonus)}</td><td>{currency(l.deductions)}</td><td><b>{currency(l.net)}</b></td><td>{l.lead_verification ? `${l.lead_verification.choice}${l.lead_verification.by ? ` · ${l.lead_verification.by}` : ''}` : '—'}</td>
            <td><Pill tone={l.held ? 'red' : l.status === 'paid' ? 'green' : l.status === 'approved' ? 'blue' : 'amber'}>{statusLabel(l)}</Pill></td>
            <td>{l.status !== 'paid' && <button className="btn btn-small" disabled={!!busy} onClick={ev => { ev.stopPropagation(); void batch(l.held ? 'Release' : 'Hold', [l], l.held ? 'release' : 'hold', l.held ? undefined : { reason: holdReason.trim() || 'Held by admin for review' }) }}>{l.held ? 'Release' : 'Hold'}</button>}</td></tr>)}</tbody></table></div>}
      </Card>
      <Card><h2>{line ? line.employee.name : 'Payroll line'}</h2>{line ? <>
        <p>Paid days <b className="right-note">{line.paid_days} / {line.working_days}</b></p>
        <p>Attendance <b className="right-note">{line.attendance_pct}%</b></p><p>Target achievement <b className="right-note">{line.target_pct}%</b></p>
        <p>Base salary <b className="right-note">{currency(line.fixed)}</b></p><p>Performance incentive <b className="right-note">{currency(line.performance)}</b></p><p>Attendance incentive <b className="right-note">{currency(line.attendance_bonus)}</b></p>
        <p>Deductions <b className="right-note">{currency(line.deductions)}</b></p><p>Adjustment <b className="right-note">{currency(line.adjustment)}</b></p>{line.adjustment_note && <p className="detail-note">{line.adjustment_note}</p>}
        <hr/><b>Net pay <span className="right-note">{currency(line.net)}</span></b>
        {line.held && <p className="detail-note">On hold: {line.hold_reason}</p>}
        {line.lead_verification?.remarks && <p className="detail-note">Team Lead: {line.lead_verification.remarks}</p>}
        {line.payment_ref && <p className="detail-note">Paid {fmtDate(line.paid_on)} · {line.payment_ref}</p>}
        {(line.status === 'calculated' || line.status === 'verified') && <div className="inline-form">
          <input className="control" type="number" value={adj} onChange={e => setAdj(e.target.value)} placeholder="Add or subtract ₹"/>
          <input className="control" value={adjNote} onChange={e => setAdjNote(e.target.value)} placeholder="Reason"/>
          <button className="btn" disabled={!!busy || !adj || !adjNote.trim()} onClick={() => { void batch('Adjustment', [line], 'adjust', { amount: line.adjustment + Number(adj), note: adjNote.trim() }); setAdj(''); setAdjNote('') }}>Add adjustment</button>
        </div>}
        {!line.held && line.status !== 'paid' && <div className="inline-form"><input className="control" value={holdReason} onChange={e => setHoldReason(e.target.value)} placeholder="Reason for a hold (optional)"/></div>}
        {line.status === 'verified' || line.status === 'calculated' ? <p className="detail-note">An adjustment sends the line back to Calculated, so verify it again.</p> : null}
      </> : <p>Select a line to see the salary breakdown and add adjustments.</p>}</Card>
    </div>
    <Card className="payment-card"><h2>Record payment</h2>
      <div className="inline-form">
        <label>Payment date<input type="date" className="control" value={payDate} onChange={e => setPayDate(e.target.value)}/></label>
        <label>Mode<select className="control" value={payMode} onChange={e => setPayMode(e.target.value)}><option>Bank transfer</option><option>Cheque</option><option>Cash</option></select></label>
        <label>Reference no.<input className="control" value={payRef} onChange={e => setPayRef(e.target.value)} placeholder="UTR / batch ref"/></label>
        <button className="btn btn-primary" disabled={!!busy || !toPay.length || !payRef.trim()} onClick={() => void batch('Mark paid', toPay, 'pay', { payment_ref: `${payRef.trim()} (${payMode})`.slice(0, 80), paid_on: payDate })}>Mark {plural(toPay.length, 'line')} paid</button>
      </div>
      <p>Payment is recorded for approved lines that aren't on hold. Each employee sees the payslip in the Executive app once it's paid.</p></Card>
  </>
}
