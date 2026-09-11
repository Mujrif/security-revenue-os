import { useQuery } from '@tanstack/react-query'
import type { OpportunityListResponse } from '../features/opportunities/types'

export default function ReportsPage() {
  const query = useQuery({
    queryKey: ['report-opportunities'],
    queryFn: async () => {
      const response = await fetch('/api/opportunities?page_size=100')
      if (!response.ok) throw new Error('Could not load reporting data')
      return response.json() as Promise<OpportunityListResponse>
    },
  })

  const items = query.data?.items || []

  const review = items.filter((x) => x.agent_priority_band === 'review').length
  const monitor = items.filter((x) => x.agent_priority_band === 'monitor').length
  const expired = items.filter((x) => x.agent_priority_band === 'expired').length

  const knownValue = items.reduce((total, item) => {
    return total + Number(item.estimated_value_max ?? item.estimated_value_min ?? 0)
  }, 0)

  const avgRelevance = items.length
    ? Math.round(
        items.reduce((sum, item) => sum + Number(item.relevance_score || 0), 0) /
          items.length,
      )
    : 0

  return (
    <div className="page">
      <header className="simple-page-header">
        <span className="eyebrow">Management intelligence</span>
        <h1>Reports</h1>
        <p>Current commercial intelligence from the canonical opportunity set.</p>
      </header>

      <div className="report-grid">
        <ReportMetric label="Opportunities" value={String(items.length)} />
        <ReportMetric label="Known market value" value={money(knownValue)} />
        <ReportMetric label="Average relevance" value={`${avgRelevance}`} />
        <ReportMetric label="Needs review" value={String(review)} />
      </div>

      <section className="dashboard-card report-breakdown">
        <header className="card-heading">
          <div>
            <span className="eyebrow">Opportunity state</span>
            <h2>Current intelligence distribution</h2>
          </div>
        </header>

        <div className="report-row">
          <span>Review</span><strong>{review}</strong>
        </div>

        <div className="report-row">
          <span>Monitor</span><strong>{monitor}</strong>
        </div>

        <div className="report-row">
          <span>Expired</span><strong>{expired}</strong>
        </div>
      </section>
    </div>
  )
}

function ReportMetric({ label, value }: { label: string; value: string }) {
  return (
    <article className="dashboard-metric">
      <span>{label}</span>
      <strong>{value}</strong>
    </article>
  )
}

function money(value: number) {
  if (!value) return '—'

  if (value >= 1_000_000)
    return `£${(value / 1_000_000).toFixed(2).replace(/\.?0+$/, '')}m`

  return `£${Math.round(value / 1000)}k`
}
