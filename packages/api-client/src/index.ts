/// <reference types="vite/client" />
// Client for the METS FastAPI backend. Set VITE_API_BASE_URL in .env.local to point elsewhere.
import type { Profile } from '@mets/types'

export type * from '@mets/types'
export const API_BASE = (import.meta.env.VITE_API_BASE_URL as string | undefined)?.replace(/\/$/, '') || 'http://localhost:8000/api/v1'

const ACCESS = 'mets.access'
const REFRESH = 'mets.refresh'
const PROFILE = 'mets.profile'

export class ApiError extends Error {
  status: number
  code: string
  constructor(status: number, code: string, message: string) { super(message); this.status = status; this.code = code }
}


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

async function parse(res: Response, invalidMessage = 'The METS service returned an unexpected response. Please try again later.') {
  if (res.status === 204) return null
  const text = await res.text()
  let body
  try {
    body = text ? JSON.parse(text) : null
  } catch {
    throw new ApiError(res.status, 'INVALID_RESPONSE', invalidMessage)
  }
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
  const unavailable = 'Sign-in is unavailable. Your credentials could not be verified. Please try again later.'
  const body = await parse(res, unavailable)
  if (typeof body?.access_token !== 'string' || !body.access_token.trim() ||
      typeof body.refresh_token !== 'string' || !body.refresh_token.trim() ||
      !body.profile || typeof body.profile !== 'object' || Array.isArray(body.profile)) {
    throw new ApiError(res.status, 'INVALID_RESPONSE', unavailable)
  }
  clearSession()
  const s = remember ? localStorage : sessionStorage
  s.setItem(ACCESS, body.access_token); s.setItem(REFRESH, body.refresh_token); s.setItem(PROFILE, JSON.stringify(body.profile))
  return body.profile
}

export async function signOut() {
  try { await api('/auth/logout', { method: 'POST' }) } catch { /* already signed out */ }
  clearSession()
}
