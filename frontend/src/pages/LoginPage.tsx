import { useState } from 'react'
import type { FormEvent } from 'react'
import { ArrowRight, ShieldCheck } from 'lucide-react'
import { useAuth } from '../features/auth/AuthContext'

export default function LoginPage() {
  const { login } = useAuth()

  const [email, setEmail] = useState('admin@stm.local')
  const [password, setPassword] = useState('')
  const [submitting, setSubmitting] = useState(false)
  const [error, setError] = useState('')

  async function submit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()

    setSubmitting(true)
    setError('')

    try {
      await login(email, password)
    } catch (err) {
      setError(
        err instanceof Error
          ? err.message
          : 'Unable to sign in.',
      )
    } finally {
      setSubmitting(false)
    }
  }

  return (
    <main className="auth-screen">
      <section className="auth-card">
        <div className="auth-brand">
          <div className="auth-brand-mark">S</div>

          <div>
            <strong>STM Revenue OS</strong>
            <span>Commercial Intelligence</span>
          </div>
        </div>

        <div className="auth-heading">
          <div className="auth-security">
            <ShieldCheck size={16} />
            Secure workspace
          </div>

          <h1>Welcome back</h1>
          <p>
            Sign in to access Commander, opportunities and controlled
            commercial actions.
          </p>
        </div>

        <form onSubmit={submit} className="auth-form">
          <label>
            <span>Email</span>
            <input
              type="email"
              autoComplete="username"
              value={email}
              onChange={(event) => setEmail(event.target.value)}
              required
            />
          </label>

          <label>
            <span>Password</span>
            <input
              type="password"
              autoComplete="current-password"
              value={password}
              onChange={(event) => setPassword(event.target.value)}
              required
              autoFocus
            />
          </label>

          {error && (
            <div className="auth-error">
              {error}
            </div>
          )}

          <button
            type="submit"
            className="auth-submit"
            disabled={submitting}
          >
            <span>{submitting ? 'Signing in…' : 'Sign in'}</span>
            {!submitting && <ArrowRight size={17} />}
          </button>
        </form>
      </section>
    </main>
  )
}
