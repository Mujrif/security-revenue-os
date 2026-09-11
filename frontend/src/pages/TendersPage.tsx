import { useQuery } from '@tanstack/react-query'
import { ExternalLink } from 'lucide-react'
import { Link } from 'react-router-dom'
import type {
  Opportunity,
  OpportunityListResponse,
} from '../features/opportunities/types'

export default function TendersPage() {
  const query = useQuery({
    queryKey: ['tenders'],
    queryFn: async () => {
      const response = await fetch('/api/opportunities?page_size=100')
      if (!response.ok) throw new Error('Could not load tenders')
      return response.json() as Promise<OpportunityListResponse>
    },
  })

  const items =
    query.data?.items.filter(
      (item) => item.opportunity_type === 'tender',
    ) || []

  return (
    <div className="page">
      <header className="simple-page-header">
        <span className="eyebrow">Procurement intelligence</span>
        <h1>Tenders</h1>
        <p>Live, planned and historic tender signals in one place.</p>
      </header>

      <section className="simple-list">
        {query.isLoading && <div className="table-state">Loading tenders…</div>}

        {items.map((item) => (
          <article className="simple-list-row" key={item.opportunity_id}>
            <div className="list-main">
              <Link to={`/opportunities/${item.opportunity_id}`}>
                <strong>{item.title}</strong>
              </Link>

              <span>
                {item.buyer_name || 'Unknown buyer'}
                {item.region ? ` · ${item.region}` : ''}
              </span>
            </div>

            <div className="list-meta">
              <span>{money(item)}</span>
              <span className={`opportunity-status status-${item.agent_priority_band}`}>
                {human(item.agent_priority_band || item.status || 'unknown')}
              </span>

              {item.source_url && (
                <a href={item.source_url} target="_blank" rel="noreferrer">
                  <ExternalLink size={14} />
                </a>
              )}
            </div>
          </article>
        ))}
      </section>
    </div>
  )
}

function money(item: Opportunity) {
  const raw = item.estimated_value_max ?? item.estimated_value_min
  if (raw == null) return 'Value unknown'

  const value = Number(raw)

  if (value >= 1_000_000)
    return `£${(value / 1_000_000).toFixed(2).replace(/\.?0+$/, '')}m`

  if (value >= 1000) return `£${Math.round(value / 1000)}k`

  return `£${value.toLocaleString('en-GB')}`
}

function human(value: string) {
  return value
    .replaceAll('_', ' ')
    .replace(/\b\w/g, (x) => x.toUpperCase())
}
