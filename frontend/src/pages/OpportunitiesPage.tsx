import { useEffect, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import {
  ArrowUpRight,
  Search,
  SlidersHorizontal,
} from 'lucide-react'
import { Link } from 'react-router-dom'
import type {
  Opportunity,
  OpportunityListResponse,
} from '../features/opportunities/types'

const bands = [
  { label: 'All', value: '' },
  { label: 'Review', value: 'review' },
  { label: 'Monitor', value: 'monitor' },
  { label: 'Expired', value: 'expired' },
]

export default function OpportunitiesPage() {
  const [input, setInput] = useState('')
  const [query, setQuery] = useState('')
  const [band, setBand] = useState('')

  useEffect(() => {
    const timer = window.setTimeout(() => {
      setQuery(input.trim())
    }, 250)

    return () => window.clearTimeout(timer)
  }, [input])

  const opportunities = useQuery({
    queryKey: ['opportunities', query, band],
    queryFn: async () => {
      const params = new URLSearchParams()

      if (query) params.set('q', query)
      if (band) params.set('band', band)

      params.set('page_size', '50')

      const response = await fetch(
        `/api/opportunities?${params.toString()}`,
      )

      if (!response.ok) {
        throw new Error('Could not load opportunities')
      }

      return response.json() as Promise<OpportunityListResponse>
    },
  })

  return (
    <div className="page opportunities-page">
      <header className="opportunities-header">
        <div>
          <span className="eyebrow">Market intelligence</span>
          <h1>Opportunities</h1>

          <p>
            Prioritised procurement signals based on relevance,
            commercial fit and evidence quality.
          </p>
        </div>

        <div className="opportunity-count">
          {opportunities.data?.total ?? '—'} opportunities
        </div>
      </header>

      <div className="opportunity-toolbar">
        <div className="opportunity-search">
          <Search size={15} />

          <input
            value={input}
            onChange={(event) => setInput(event.target.value)}
            placeholder="Search opportunity or buyer"
          />
        </div>

        <div className="band-filter">
          {bands.map((item) => (
            <button
              key={item.value}
              className={band === item.value ? 'active' : ''}
              onClick={() => setBand(item.value)}
            >
              {item.label}
            </button>
          ))}
        </div>

        <button className="filter-button">
          <SlidersHorizontal size={14} />
          Filters
        </button>
      </div>

      <section className="opportunity-table-shell">
        {opportunities.isLoading ? (
          <div className="table-state">Loading opportunities…</div>
        ) : opportunities.isError ? (
          <div className="table-state error">
            Could not load Security Revenue OS data.
          </div>
        ) : opportunities.data?.items.length === 0 ? (
          <div className="table-state">
            No opportunities match these filters.
          </div>
        ) : (
          <div className="opportunity-table-wrap">
            <table className="opportunity-table">
              <thead>
                <tr>
                  <th>Opportunity</th>
                  <th>Value</th>
                  <th>Stage</th>
                  <th>Relevance</th>
                  <th>Fit</th>
                  <th>Confidence</th>
                  <th>Evidence</th>
                  <th />
                </tr>
              </thead>

              <tbody>
                {opportunities.data?.items.map((item) => (
                  <OpportunityRow
                    key={item.opportunity_id}
                    item={item}
                  />
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </div>
  )
}

function OpportunityRow({ item }: { item: Opportunity }) {
  return (
    <tr>
      <td className="opportunity-primary">
        <Link to={`/opportunities/${item.opportunity_id}`}>
          <strong>{item.title}</strong>
        </Link>

        <span>
          {item.buyer_name || 'Buyer unknown'}
          {item.matched_sector_name
            ? ` · ${item.matched_sector_name}`
            : ''}
        </span>

        {item.requires_agent_review && (
          <small>AI review required</small>
        )}
      </td>

      <td>{formatMoney(item)}</td>

      <td>
        <StatusBadge item={item} />
      </td>

      <td>
        <Score value={item.relevance_score} />
      </td>

      <td>
        <Score value={item.fit_score} />
      </td>

      <td>
        <Score value={item.confidence_score} />
      </td>

      <td>
        <Score
          value={item.evidence_coverage_percent}
          suffix="%"
        />
      </td>

      <td className="row-open">
        <Link
          to={`/opportunities/${item.opportunity_id}`}
          aria-label={`Open ${item.title}`}
        >
          <ArrowUpRight size={15} />
        </Link>
      </td>
    </tr>
  )
}

function StatusBadge({ item }: { item: Opportunity }) {
  const value =
    item.agent_priority_band ||
    item.lifecycle_bucket ||
    item.status ||
    'unknown'

  return (
    <span className={`opportunity-status status-${slug(value)}`}>
      {humanise(value)}
    </span>
  )
}

function Score({
  value,
  suffix = '',
}: {
  value: number | string | null
  suffix?: string
}) {
  if (value === null || value === undefined) {
    return <span className="score-null">—</span>
  }

  const number = Number(value)

  return (
    <span className="table-score">
      {Number.isFinite(number)
        ? Math.round(number)
        : value}
      {suffix}
    </span>
  )
}

function formatMoney(item: Opportunity) {
  const raw =
    item.estimated_value_max ??
    item.estimated_value_min

  if (raw === null || raw === undefined) return '—'

  const value = Number(raw)

  if (!Number.isFinite(value)) return '—'

  if (value >= 1_000_000) {
    return `£${(value / 1_000_000)
      .toFixed(value % 1_000_000 === 0 ? 0 : 2)
      .replace(/\.?0+$/, '')}m`
  }

  if (value >= 1_000) {
    return `£${Math.round(value / 1_000)}k`
  }

  return `£${value.toLocaleString('en-GB')}`
}

function humanise(value: string) {
  return value
    .replaceAll('_', ' ')
    .replace(/\b\w/g, (letter) => letter.toUpperCase())
}

function slug(value: string) {
  return value.toLowerCase().replace(/[^a-z0-9]+/g, '-')
}
