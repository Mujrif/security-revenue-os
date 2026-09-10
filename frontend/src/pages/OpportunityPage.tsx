import { useQuery } from '@tanstack/react-query'
import {
  ArrowLeft,
  ExternalLink,
  MessageSquare,
  AlertCircle,
} from 'lucide-react'
import { Link, useParams } from 'react-router-dom'
import type { Opportunity } from '../features/opportunities/types'

export default function OpportunityPage() {
  const { id } = useParams()

  const query = useQuery({
    queryKey: ['opportunity', id],
    queryFn: async () => {
      const response = await fetch(`/api/opportunities/${id}`)
      if (!response.ok) throw new Error('Opportunity not found')
      return response.json() as Promise<Opportunity>
    },
    enabled: Boolean(id),
  })

  if (query.isLoading) {
    return <div className="page table-state">Loading opportunity…</div>
  }

  if (query.isError || !query.data) {
    return <div className="page table-state error">Could not load opportunity.</div>
  }

  const item = query.data

  const commanderPrompt =
    `Review the opportunity "${item.title}" (${item.opportunity_id}). ` +
    `Tell me its current commercial position, important evidence gaps, risks and the next best human action.`

  return (
    <div className="page opportunity-detail">
      <Link to="/opportunities" className="back-link">
        <ArrowLeft size={14} />
        Opportunities
      </Link>

      <header className="opportunity-detail-header">
        <div>
          <div className="opportunity-header-meta">
            <span>{item.buyer_name || 'Buyer unknown'}</span>
            {item.matched_sector_name && <span>· {item.matched_sector_name}</span>}
          </div>

          <h1>{item.title}</h1>

          <div className="opportunity-header-tags">
            <Status item={item} />

            {item.requires_agent_review && (
              <span className="review-required">
                <AlertCircle size={12} />
                AI review required
              </span>
            )}
          </div>
        </div>

        <Link
          className="commander-action"
          to={`/chat?prefill=${encodeURIComponent(commanderPrompt)}`}
        >
          <MessageSquare size={15} />
          Ask Commander
        </Link>
      </header>

      <section className="detail-metrics">
        <Metric label="Estimated value" value={money(item)} />
        <Metric label="Relevance" value={score(item.relevance_score)} />
        <Metric label="Revenue fit" value={score(item.fit_score)} />
        <Metric label="Confidence" value={score(item.confidence_score)} />
        <Metric
          label="Evidence"
          value={
            item.evidence_coverage_percent != null
              ? `${Math.round(Number(item.evidence_coverage_percent))}%`
              : '—'
          }
        />
      </section>

      <div className="detail-columns">
        <section className="detail-card">
          <header>
            <span className="eyebrow">Commercial position</span>
            <h2>Opportunity overview</h2>
          </header>

          <DetailRow label="Buyer" value={item.buyer_name} />
          <DetailRow label="Sector" value={item.matched_sector_name} />
          <DetailRow label="Service" value={item.matched_service_name} />
          <DetailRow label="Region" value={item.region} />
          <DetailRow label="Eligibility" value={human(item.eligibility_status)} />
          <DetailRow label="Lifecycle" value={human(item.lifecycle_bucket)} />
          <DetailRow label="Decision" value={human(item.latest_decision)} />
        </section>

        <section className="detail-card">
          <header>
            <span className="eyebrow">Procurement</span>
            <h2>Timing & source</h2>
          </header>

          <DetailRow label="Status" value={human(item.status)} />
          <DetailRow label="Published" value={date(item.published_at)} />
          <DetailRow label="Deadline" value={date(item.deadline_at)} />
          <DetailRow label="External ID" value={item.external_id} />

          <div className="detail-source">
            {item.source_url ? (
              <a href={item.source_url} target="_blank" rel="noreferrer">
                Open procurement source
                <ExternalLink size={13} />
              </a>
            ) : (
              <span>Source URL not normalised</span>
            )}
          </div>
        </section>
      </div>

      <section className="detail-card detail-intelligence">
        <header>
          <span className="eyebrow">Decision intelligence</span>
          <h2>Current evidence state</h2>
        </header>

        <div className="evidence-grid">
          <Evidence
            label="Relevance"
            value={score(item.relevance_score)}
            text="Alignment with STM's security capability model."
          />

          <Evidence
            label="Commercial fit"
            value={score(item.fit_score)}
            text="Current revenue-fit assessment."
          />

          <Evidence
            label="Confidence"
            value={score(item.confidence_score)}
            text="Confidence in the current assessment."
          />

          <Evidence
            label="Evidence coverage"
            value={
              item.evidence_coverage_percent != null
                ? `${Math.round(Number(item.evidence_coverage_percent))}%`
                : '—'
            }
            text="How much decision evidence is currently available."
          />
        </div>
      </section>
    </div>
  )
}

function Metric({ label, value }: { label: string; value: string }) {
  return (
    <div className="detail-metric">
      <span>{label}</span>
      <strong>{value}</strong>
    </div>
  )
}

function DetailRow({
  label,
  value,
}: {
  label: string
  value: string | null | undefined
}) {
  return (
    <div className="detail-row">
      <span>{label}</span>
      <strong>{value || '—'}</strong>
    </div>
  )
}

function Evidence({
  label,
  value,
  text,
}: {
  label: string
  value: string
  text: string
}) {
  return (
    <div className="evidence-card">
      <strong>{value}</strong>
      <span>{label}</span>
      <p>{text}</p>
    </div>
  )
}

function Status({ item }: { item: Opportunity }) {
  const value =
    item.agent_priority_band ||
    item.lifecycle_bucket ||
    item.status ||
    'unknown'

  return (
    <span className={`opportunity-status status-${slug(value)}`}>
      {human(value)}
    </span>
  )
}

function score(value: number | string | null) {
  return value == null ? '—' : Math.round(Number(value)).toString()
}

function money(item: Opportunity) {
  const raw = item.estimated_value_max ?? item.estimated_value_min
  if (raw == null) return '—'

  const n = Number(raw)

  if (n >= 1_000_000)
    return `£${(n / 1_000_000).toFixed(2).replace(/\.?0+$/, '')}m`

  if (n >= 1000) return `£${Math.round(n / 1000)}k`

  return `£${n.toLocaleString('en-GB')}`
}

function date(value: string | null) {
  if (!value) return 'Not confirmed'

  return new Intl.DateTimeFormat('en-GB', {
    day: '2-digit',
    month: 'short',
    year: 'numeric',
  }).format(new Date(value))
}

function human(value: string | null | undefined) {
  if (!value) return '—'

  return value
    .replaceAll('_', ' ')
    .replace(/\b\w/g, (x) => x.toUpperCase())
}

function slug(value: string) {
  return value.toLowerCase().replace(/[^a-z0-9]+/g, '-')
}
