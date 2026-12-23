import { useState, type FormEvent } from 'react'
import { API_BASE, signIn, type Profile } from '@mets/api-client'

export function SignIn({ onSignIn }: { onSignIn: (p: Profile) => void }) {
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
        <p>Employees, teams, GPS attendance, visit approvals, targets and payroll in one place.</p>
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
