import {
  ArrowRight,
  BadgeCheck,
  CircleAlert,
  ShieldCheck,
  TrainFront,
} from 'lucide-react'
import { Link } from 'react-router-dom'

const metrics = [
  {
    label: 'Live canonical matches',
    value: '1',
    meta: 'Backend result',
    live: true,
  },
  {
    label: 'Qualified market value',
    value: '£4.8m',
    meta: 'Illustrative until DB-connected',
  },
  {
    label: 'Active pursuit pipeline',
    value: '£1.35m',
    meta: 'Illustrative until DB-connected',
  },
  {
    label: 'Weighted revenue',
    value: '£640k',
    meta: 'Illustrative until DB-connected',
  },
  {
    label: 'Decision SLA',
    value: '82%',
    meta: 'Illustrative · ↑ 9 pts',
  },
  {
    label: 'Noise removed',
    value: '29',
    meta: 'Suppressed before commercial review',
    live: true,
  },
]

const funnel = [
  ['30', 'Discovered', '£18.4m'],
  ['9', 'Relevant', '£6.7m'],
  ['4', 'Qualified', '£4.8m'],
  ['3', 'Review', '£2.1m'],
  ['2', 'Pursuit', '£1.35m'],
  ['1', 'Bid', '£540k'],
  ['0', 'Won', '£0'],
]

const decisions = [
  {
    score: '90',
    title: 'Security & Fire Maintenance',
    detail: 'NHS Wales · procurement review required',
    badge: '2 blockers',
    tone: 'warning',
  },
  {
    score: '0',
    title: 'Cyber Security Services 3',
    detail: 'Cyber-only requirement correctly suppressed',
    badge: 'Noise removed',
    tone: 'neutral',
  },
  {
    score: '—',
    title: 'Commercial thresholds incomplete',
    detail: 'Preferred contract range and margin floor still required',
    badge: 'Configure',
    tone: 'neutral',
  },
]

const strategicSignals = [
  {
    icon: ShieldCheck,
    eyebrow: 'Capability signal',
    title: 'National service coverage',
    copy:
      'Nationwide professional, trained and licensed security personnel supported by 24-hour control capability.',
    badge: 'Verified',
  },
  {
    icon: TrainFront,
    eyebrow: 'Strategic vertical',
    title: 'Rail & transport depth',
    copy:
      'Rail security, RSAS teams, route-crime reduction, revenue protection and customer-facing security create strong market affinity.',
    badge: 'Priority',
  },
  {
    icon: BadgeCheck,
    eyebrow: 'Evidence strength',
    title: 'Accreditation coverage',
    copy:
      'SIA ACS, NSI Gold, ISO standards, RSAS, CSAS and RISQS can become machine-readable qualification evidence.',
    badge: '13 seeded',
  },
]

export default function DashboardPage() {
  return (
    <div className="page dashboard-page">
      <section className="dashboard-intro">
        <div>
          <span className="eyebrow">Executive decision layer</span>
          <h1>Commercial command centre</h1>
          <p>
            See what STM should pursue, what is blocking action and how market
            intelligence converts into pipeline.
          </p>
        </div>

        <Link className="quiet-action" to="/opportunities">
          Review opportunities
          <ArrowRight size={15} />
        </Link>
      </section>

      <section className="dashboard-metrics">
        {metrics.map((metric) => (
          <article className="dashboard-metric" key={metric.label}>
            <div className="metric-label-row">
              <span>{metric.label}</span>
              {metric.live && <i className="live-indicator" />}
            </div>

            <strong>{metric.value}</strong>
            <small>{metric.meta}</small>
          </article>
        ))}
      </section>

      <div className="dashboard-columns">
        <section className="dashboard-card">
          <header className="card-heading">
            <div>
              <span className="eyebrow">Revenue funnel</span>
              <h2>Market to pursuit</h2>
            </div>

            <span className="subtle-badge">Illustrative</span>
          </header>

          <div className="funnel">
            {funnel.map(([count, label, value]) => (
              <div
                className={`funnel-item ${
                  label === 'Qualified' || label === 'Pursuit'
                    ? 'focus'
                    : ''
                }`}
                key={label}
              >
                <strong>{count}</strong>
                <span>{label}</span>
                <small>{value}</small>
              </div>
            ))}
          </div>

          <div className="conversion-list">
            <Conversion
              label="Relevant → Qualified"
              value={44}
              target="Target 35%+"
            />

            <Conversion
              label="Qualified → Pursuit"
              value={50}
              target="Target 45%+"
            />

            <Conversion
              label="Pursuit → Bid"
              value={50}
              target="Watch"
            />
          </div>
        </section>

        <section className="dashboard-card">
          <header className="card-heading">
            <div>
              <span className="eyebrow">Decision queue</span>
              <h2>What needs attention</h2>
            </div>

            <span className="live-badge">1 live</span>
          </header>

          <div className="decision-list">
            {decisions.map((item) => (
              <div className="decision-row" key={item.title}>
                <div
                  className={`decision-score ${
                    item.score === '0' || item.score === '—'
                      ? 'muted'
                      : ''
                  }`}
                >
                  {item.score}
                </div>

                <div className="decision-copy">
                  <strong>{item.title}</strong>
                  <span>{item.detail}</span>
                </div>

                <span className={`decision-badge ${item.tone}`}>
                  {item.badge}
                </span>
              </div>
            ))}
          </div>
        </section>
      </div>

      <section className="dashboard-section">
        <div className="section-heading">
          <span className="eyebrow">Company intelligence</span>
          <h2>Strategic fit at a glance</h2>
        </div>

        <div className="signal-grid">
          {strategicSignals.map(({ icon: Icon, ...signal }) => (
            <article className="signal-card" key={signal.title}>
              <div className="signal-icon">
                <Icon size={17} strokeWidth={1.8} />
              </div>

              <span className="eyebrow">{signal.eyebrow}</span>
              <h3>{signal.title}</h3>
              <p>{signal.copy}</p>

              <span className="signal-badge">{signal.badge}</span>
            </article>
          ))}
        </div>
      </section>

      <div className="dashboard-footnote">
        <CircleAlert size={13} />
        <span>
          Metrics marked illustrative will be replaced by live Security Revenue
          OS calculations as each data endpoint is connected.
        </span>
      </div>
    </div>
  )
}

function Conversion({
  label,
  value,
  target,
}: {
  label: string
  value: number
  target: string
}) {
  return (
    <div className="conversion-row">
      <span>{label}</span>

      <div className="conversion-track">
        <i style={{ width: `${value}%` }} />
      </div>

      <strong>{value}%</strong>
      <small>{target}</small>
    </div>
  )
}
