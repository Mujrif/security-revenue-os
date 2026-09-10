import { useQuery } from '@tanstack/react-query'
import { CheckCircle2, Clock3, ShieldCheck } from 'lucide-react'

type Approval = {
  action_id?: string
  action_type?: string
  status?: string
  requested_by?: string
  rationale?: string
  payload?: Record<string, unknown>
  governance_recommendation?: string
  human_decision?: string
}

export default function ApprovalsPage() {
  const query = useQuery({
    queryKey: ['approvals'],
    queryFn: async () => {
      const response = await fetch('/api/approvals')
      if (!response.ok) throw new Error('Could not load approvals')
      return response.json() as Promise<{ items: Approval[] }>
    },
  })

  return (
    <div className="page">
      <header className="simple-page-header">
        <div>
          <span className="eyebrow">Human control plane</span>
          <h1>Approvals</h1>
          <p>Review consequential actions before execution.</p>
        </div>
      </header>

      <section className="approval-list">
        {query.isLoading && <div className="table-state">Loading approvals…</div>}

        {query.isError && (
          <div className="table-state error">Could not load approvals.</div>
        )}

        {query.data?.items.length === 0 && (
          <div className="table-state">No actions awaiting review.</div>
        )}

        {query.data?.items.map((item, index) => (
          <article
            className="approval-card"
            key={item.action_id || index}
          >
            <div className="approval-icon">
              {item.status === 'human_approved'
                ? <CheckCircle2 size={17} />
                : item.status === 'pending_human'
                  ? <Clock3 size={17} />
                  : <ShieldCheck size={17} />}
            </div>

            <div className="approval-main">
              <div className="approval-top">
                <strong>{human(item.action_type || 'Action')}</strong>

                <span className={`approval-status status-${item.status}`}>
                  {human(item.status || 'unknown')}
                </span>
              </div>

              <p>{item.rationale || 'No rationale supplied.'}</p>

              <div className="approval-meta">
                Requested by {human(item.requested_by || 'system')}
              </div>
            </div>
          </article>
        ))}
      </section>
    </div>
  )
}

function human(value: string) {
  return value
    .replaceAll('_', ' ')
    .replace(/\b\w/g, (x) => x.toUpperCase())
}
