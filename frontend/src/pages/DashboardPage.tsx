const metrics = [
  { label: 'Qualified pipeline', value: '£4.8m' },
  { label: 'Needs investigation', value: '£1.75m' },
  { label: 'Priority opportunities', value: '7' },
  { label: 'Human decisions', value: '3' },
]

export default function DashboardPage() {
  return (
    <div className="page">
      <div className="page-heading">
        <div>
          <h1>Dashboard</h1>
          <p>Your commercial position at a glance.</p>
        </div>
      </div>

      <div className="metric-grid">
        {metrics.map((metric) => (
          <div className="metric-card" key={metric.label}>
            <span>{metric.label}</span>
            <strong>{metric.value}</strong>
          </div>
        ))}
      </div>

      <section className="surface">
        <div className="surface-heading">
          <div>
            <h2>Priority opportunities</h2>
            <p>Highest-value opportunities requiring attention.</p>
          </div>
        </div>

        <div className="opportunity-row">
          <div>
            <strong>Remote CCTV – All Fleet</strong>
            <span>WM Trains Limited · Transport</span>
          </div>

          <div className="opportunity-meta">
            <span>£1.75m</span>
            <span className="status-pill">Investigate</span>
          </div>
        </div>
      </section>
    </div>
  )
}
