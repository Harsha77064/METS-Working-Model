import { useEffect, useState, type Dispatch, type ReactNode, type SetStateAction } from 'react'
import { MapPin, Plus, TriangleAlert, X } from 'lucide-react'
import type { ApiEmployee, ApiTeam, Profile } from './api'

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

// ---------------------------------------------------------------- data loading

export function useLoad<T>(load: () => Promise<T>, deps: unknown[]) {
  const [data, setData] = useState<T | null>(null)
  const [error, setError] = useState('')
  const [loading, setLoading] = useState(true)
  const [tick, setTick] = useState(0)
  useEffect(() => {
    let live = true
    setLoading(true); setError('')
    load().then(d => { if (live) { setData(d); setLoading(false) } }, (e: unknown) => { if (live) { setError(e instanceof Error ? e.message : String(e)); setLoading(false) } })
    return () => { live = false }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [...deps, tick])
  return { data, setData: setData as Dispatch<SetStateAction<T | null>>, error, loading, reload: () => setTick(t => t + 1) }
}

export function LoadState({ loading, error, reload, empty }: { loading: boolean; error: string; reload: () => void; empty?: string | false }) {
  if (error) return <div className="load-note error-note"><TriangleAlert size={16}/><span>{error}</span><button className="btn btn-small" onClick={reload}>Retry</button></div>
  if (loading) return <div className="load-note">Loading…</div>
  return empty ? <div className="load-note">{empty}</div> : null
}

// ---------------------------------------------------------------- formatting

const TZ = 'Asia/Kolkata'
const asDate = (v: string) => new Date(v.length === 10 ? `${v}T00:00:00` : v)
export const fmtDate = (v?: string | null) => v ? asDate(v).toLocaleDateString('en-GB', { day: '2-digit', month: 'short', year: 'numeric', ...(v.length > 10 ? { timeZone: TZ } : {}) }) : '—'
export const fmtTime = (v?: string | null) => v ? new Date(v).toLocaleTimeString('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: TZ }) : '—'
export const fmtDateTime = (v?: string | null) => v ? `${fmtDate(v)} ${fmtTime(v)}` : '—'
export const currency = (value: number) => `₹ ${Math.round(value).toLocaleString('en-IN')}`
export const initials = (name: string) => name.trim().split(/\s+/).map(p => p[0]).join('').slice(0, 2).toUpperCase()
export const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? '' : 's'}`
export const titleCase = (s: string) => s.replace(/_/g, ' ').replace(/^\w/, c => c.toUpperCase())

function monthKey(d: Date) { return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}` }
export const thisMonth = () => monthKey(new Date())
export const lastMonth = () => { const d = new Date(); d.setDate(1); d.setMonth(d.getMonth() - 1); return monthKey(d) }
export const monthName = (m: string) => new Date(`${m}-01T00:00:00`).toLocaleDateString('en-GB', { month: 'short', year: 'numeric' })
export const monthRange = (m: string) => { const [y, mo] = m.split('-').map(Number); return { from: `${m}-01`, to: `${m}-${String(new Date(y, mo, 0).getDate()).padStart(2, '0')}` } }
export const todayIso = () => { const d = new Date(); return `${monthKey(d)}-${String(d.getDate()).padStart(2, '0')}` }

export function downloadCsv(filename: string, headers: string[], rows: (string | number | null | undefined)[][]) {
  const csv = [headers, ...rows].map(row => row.map(v => `"${String(v ?? '').replace(/"/g, '""')}"`).join(',')).join('\r\n')
  const url = URL.createObjectURL(new Blob(['﻿' + csv], { type: 'text/csv;charset=utf-8' }))
  const a = document.createElement('a'); a.href = url; a.download = filename; a.click(); URL.revokeObjectURL(url)
}

// ---------------------------------------------------------------- building blocks

export function PageHeading({ title, subtitle, action, onAction, children }: { title: string; subtitle: string; action?: string; onAction?: () => void; children?: ReactNode }) {
  return <div className="page-heading"><div><h1>{title}</h1><p>{subtitle}</p></div><div className="heading-tools">{children}{action && <button className="btn btn-primary" onClick={onAction}><Plus size={16}/>{action}</button>}</div></div>
}

export function Card({ children, className = '', onClick }: { children: ReactNode; className?: string; onClick?: () => void }) {
  return <section className={`card ${className} ${onClick ? 'card-actionable' : ''}`} onClick={onClick} role={onClick ? 'button' : undefined} tabIndex={onClick ? 0 : undefined} onKeyDown={onClick ? e => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); onClick() } } : undefined}>{children}</section>
}

export function DialogFrame({ title, description, onClose, children }: { title: string; description: string; onClose: () => void; children: ReactNode }) {
  return <div className="dialog-backdrop" onMouseDown={e => { if (e.target === e.currentTarget) onClose() }}><section className="dialog-card" role="dialog" aria-modal="true" aria-labelledby="dialog-title"><header className="dialog-header"><div><h2 id="dialog-title">{title}</h2><p>{description}</p></div><button className="icon-button" type="button" onClick={onClose} aria-label="Close dialog"><X size={18}/></button></header>{children}</section></div>
}

export function Tabs({ items, value, onChange }: { items: [string, string][]; value: string; onChange: (key: string) => void }) {
  return <div className="module-tabs">{items.map(([key, label]) => <button key={key} className={value === key ? 'tab-active' : ''} onClick={() => onChange(key)}>{label}</button>)}</div>
}

export function Pill({ tone, children }: { tone: 'green' | 'amber' | 'red' | 'blue' | 'gray'; children: ReactNode }) { return <span className={`pill ${tone}`}>{children}</span> }

export function Progress({ pct }: { pct: number }) {
  return <><div className="progress"><i style={{ width: `${Math.max(0, Math.min(100, pct))}%`, background: pct > 80 ? '#188a57' : pct > 55 ? '#315be3' : '#c43e3e' }}/></div><small>{Math.round(pct)}%</small></>
}

export function BarList({ rows, empty = 'No data for this period.' }: { rows: { label: string; value: number }[]; empty?: string }) {
  if (!rows.length) return <p className="load-note">{empty}</p>
  return <div className="bar-list">{rows.map(r => <div className="bar-list-row" key={r.label}><span>{r.label}</span><Progress pct={r.value}/></div>)}</div>
}

// A number field that saves when you leave it, not on every keystroke.
export function EditableNumber({ value, onSave, allowEmpty = false, placeholder, compact = false }: { value: number | null; onSave: (v: number | null) => void; allowEmpty?: boolean; placeholder?: string; compact?: boolean }) {
  const [text, setText] = useState(value == null ? '' : String(value))
  useEffect(() => setText(value == null ? '' : String(value)), [value])
  const commit = () => {
    const next = text.trim() === '' ? null : Number(text)
    if (next === value || (next === null && !allowEmpty) || (next !== null && Number.isNaN(next))) { setText(value == null ? '' : String(value)); return }
    onSave(next)
  }
  return <input className={compact ? 'control control-compact' : 'control'} type="number" value={text} placeholder={placeholder} onChange={e => setText(e.target.value)} onBlur={commit} onKeyDown={e => { if (e.key === 'Enter') (e.target as HTMLInputElement).blur() }}/>
}

export function EditableText({ value, onSave }: { value: string; onSave: (v: string) => void }) {
  const [text, setText] = useState(value)
  useEffect(() => setText(value), [value])
  return <input className="control" value={text} onChange={e => setText(e.target.value)} onBlur={() => { if (text.trim() && text !== value) onSave(text.trim()); else setText(value) }} onKeyDown={e => { if (e.key === 'Enter') (e.target as HTMLInputElement).blur() }}/>
}

export function MapPlaceholder({ caption }: { caption: string }) {
  return <div className="map-placeholder larger"><div className="map-roads"/><span className="map-marker marker-one"><MapPin size={24} fill="currentColor"/></span><span className="map-marker marker-two"><MapPin size={24} fill="currentColor"/></span><span className="map-marker marker-three"><MapPin size={24} fill="currentColor"/></span><b>{caption}</b></div>
}

export const WORK_DAYS: [string, string][] = [['1,2,3,4,5,6', 'Mon–Sat'], ['1,2,3,4,5', 'Mon–Fri'], ['1,2,3,4,5,6,7', 'Every day']]
export const scheduleLabel = (t: ApiTeam) => `${WORK_DAYS.find(([k]) => k === t.work_days)?.[1] || `Days ${t.work_days}`} ${t.shift_start}–${t.shift_end}`
