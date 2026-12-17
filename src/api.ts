// Client for the METS FastAPI backend. Set VITE_API_BASE_URL in .env.local to point elsewhere.
export const API_BASE = (import.meta.env.VITE_API_BASE_URL as string | undefined)?.replace(/\/$/, '') || 'http://localhost:8000/api/v1'

const ACCESS = 'mets.access'
const REFRESH = 'mets.refresh'
const PROFILE = 'mets.profile'

export class ApiError extends Error {
  status: number
  code: string
  constructor(status: number, code: string, message: string) { super(message); this.status = status; this.code = code }
}

export type Profile = { id: number; employee_id: string; name: string; role: string; role_code: string; mobile: string | null }

// "Keep me signed in" stores tokens in localStorage; otherwise they last until the tab closes.
function store(): Storage { return localStorage.getItem(REFRESH) ? localStorage : sessionStorage }
function read(key: string) { return localStorage.getItem(key) ?? sessionStorage.getItem(key) }

export function savedProfile(): Profile | null {
  const raw = read(PROFILE)
  return raw && read(REFRESH) ? JSON.parse(raw) as Profile : null
}

function clearSession() { for (const s of [localStorage, sessionStorage]) { s.removeItem(ACCESS); s.removeItem(REFRESH); s.removeItem(PROFILE) } }

let onSignedOut: () => void = () => {}
export function setSignedOutHandler(handler: () => void) { onSignedOut = handler }

async function parse(res: Response) {
  if (res.status === 204) return null
  const text = await res.text()
  const body = text ? JSON.parse(text) : null
  if (!res.ok) throw new ApiError(res.status, body?.code || 'ERROR', typeof body?.detail === 'string' ? body.detail : `Request failed (${res.status})`)
  return body
}

let refreshing: Promise<boolean> | null = null
async function refresh(): Promise<boolean> {
  const token = read(REFRESH)
  if (!token) return false
  refreshing ??= fetch(`${API_BASE}/auth/refresh`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ refresh_token: token }) })
    .then(async res => {
      if (!res.ok) return false
      const body = await res.json()
      const s = store(); s.setItem(ACCESS, body.access_token); s.setItem(REFRESH, body.refresh_token)
      return true
    })
    .catch(() => false)
    .finally(() => { refreshing = null })
  return refreshing
}

export async function api<T = any>(path: string, options: { method?: string; body?: unknown } = {}): Promise<T> {
  const form = options.body instanceof FormData
  const send = () => fetch(`${API_BASE}${path}`, {
    method: options.method || 'GET',
    headers: { Authorization: `Bearer ${read(ACCESS) || ''}`, ...(options.body !== undefined && !form ? { 'Content-Type': 'application/json' } : {}) },
    body: options.body === undefined ? undefined : form ? options.body as FormData : JSON.stringify(options.body),
  })
  let res: Response
  try { res = await send() } catch { throw new ApiError(0, 'NETWORK', `Can't reach the METS server at ${API_BASE}. Is it running?`) }
  if (res.status === 401 && await refresh()) res = await send()
  if (res.status === 401) { clearSession(); onSignedOut(); throw new ApiError(401, 'SESSION_EXPIRED', 'Your session ended. Please sign in again.') }
  return parse(res)
}

export async function signIn(login: string, password: string, remember: boolean): Promise<Profile> {
  let res: Response
  try {
    res = await fetch(`${API_BASE}/auth/admin/login`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ login, password }) })
  } catch { throw new ApiError(0, 'NETWORK', `Can't reach the METS server at ${API_BASE}. Is it running?`) }
  const body = await parse(res)
  clearSession()
  const s = remember ? localStorage : sessionStorage
  s.setItem(ACCESS, body.access_token); s.setItem(REFRESH, body.refresh_token); s.setItem(PROFILE, JSON.stringify(body.profile))
  return body.profile
}

export async function signOut() {
  try { await api('/auth/logout', { method: 'POST' }) } catch { /* already signed out */ }
  clearSession()
}

// ---------------------------------------------------------------- response shapes

export type Brief = { id: number; code: string; name: string; role: string }
export type ApiEmployee = { id: number; code: string; name: string; email: string | null; phone: string | null; alternate_phone: string | null; blood_group: string | null; role: 'admin' | 'team_lead' | 'executive'; role_label: string; team: { id: number; name: string } | null; lead: Brief | null; territory: string | null; joined_on: string | null; status: 'active' | 'inactive'; face_enrolled: boolean; bank_account_last4: string | null; salary_structure_id: number | null }
export type ApiTeam = { id: number; name: string; lead: Brief | null; members: number; territories: string; shift_start: string; shift_end: string; work_days: string; daily_visit_target: number; status: string }
export type ApiDashboard = { date: string; headcount: number; attendance: { checked_in: number; late: number; on_leave: number }; visits: Record<'pending' | 'escalated' | 'correction' | 'approved' | 'rejected', number>; pending_reviews: { leave: number; attendance_exceptions: number; escalated_visits: number }; visit_trend: { day: string; visits: number; approved: number }[]; teams: { id: number; name: string; lead: string | null; present: number; headcount: number; visits_approved: number; achievement_pct: number }[] }
export type ApiRequest = { id: number; employee: Brief; status: string; review_note: string | null; created_at: string; start_date?: string; end_date?: string; days?: number; leave_type?: string; reason?: string | null; kind?: 'face' | 'correction'; work_date?: string; detail?: string | null }
export type ApiAttendanceRow = { employee: Brief; team: string | null; present: number; late: number; absent: number; leave: number; holiday?: number; weekly_off?: number; working_days: number; attendance_pct: number }
export type ApiHoliday = { id: number; name: string; date: string; type: string }
export type ApiLive = { employee: Brief; team: string; attendance_status: string; location: { latitude: number; longitude: number; accuracy_m: number | null; captured_at: string; freshness: 'live' | 'stale' } | null }
export type ApiVisit = { id: string; db_id: number; outlet_name: string; area: string | null; outlet_type: string | null; status: 'pending' | 'escalated' | 'correction' | 'approved' | 'rejected'; created_at: string; submitted_at: string | null; location: string | null; geo: { latitude: number; longitude: number; accuracy_m: number | null } | null; purpose: string; contact_person: string | null; notes: string | null; team_lead_comment: string | null; photos: { id: number; url: string; label: string | null }[]; order_value: number | null; history: { title: string; by: string; time: string; status?: string; note?: string | null }[]; employee: Brief; flags: { code: string; message: string }[]; version: number; allowed_actions: string[] }
export type ApiMetric = { metric: string; label: string; unit: string | null; is_money: boolean }
export type ApiTarget = { id: number; employee_id: number; metric: string; label: string; unit: string | null; is_money: boolean; period: string; target: number; achieved: number; remaining: number; achievement_pct: number; employee: Brief }
export type ApiStructure = { id: number; code: string; name: string; version: number; effective_from: string | null; fixed_amount: number }
export type ApiComponent = { id: number; name: string; kind: 'earning' | 'deduction'; calculation: 'base' | 'fixed' | 'attendance_threshold' | 'achievement_slab'; amount: number; threshold: number | null; enabled: boolean }
export type ApiRule = { id: number; min_achievement: number; max_achievement: number | null; payout: number; min_attendance: number }
export type ApiDeduction = { id: number; name: string; amount: number; mode: 'fixed' | 'per_absence'; enabled: boolean }
export type ApiPayrollLine = { id: number; employee: Brief; period: string; working_days: number; paid_days: number; absences: number; fixed: number; attendance_pct: number; target_pct: number; performance: number; attendance_bonus: number; deductions: number; adjustment: number; adjustment_note: string | null; net: number; status: 'calculated' | 'verified' | 'approved' | 'paid'; held: boolean; hold_reason: string | null; payment_ref: string | null; paid_on: string | null; lead_verification: { choice: string; remarks: string | null; by: string | null } | null }
export type ApiAudit = { id: number; actor: Brief | null; action: string; entity: string; entity_id: string | null; detail: Record<string, unknown>; created_at: string }
export type ApiNotification = { id: number; title: string; body: string | null; record_type: string | null; read: boolean; created_at: string }
