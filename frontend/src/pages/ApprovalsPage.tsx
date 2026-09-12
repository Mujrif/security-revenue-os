import {
  useMutation,
  useQuery,
  useQueryClient,
} from '@tanstack/react-query'
import {
  Check,
  CheckCircle2,
  Clock3,
  ShieldCheck,
  X,
} from 'lucide-react'
import { useAuth } from '../features/auth/AuthContext'

type Approval = {
  id?: string
  action_id?: string
  action_type?: string
  status?: string
  requested_by?: string
  rationale?: string
  payload?: Record<string, unknown>
  governance_recommendation?: string
  human_decision?: string
  human_decided_by?: string
}

type Decision = 'approved' | 'rejected'

export default function ApprovalsPage() {
  const queryClient = useQueryClient()
  const { user } = useAuth()

  const canDecide =
    user?.role === 'admin' ||
    user?.role === 'manager'

  const query = useQuery({
    queryKey: ['approvals'],
    queryFn: async () => {
      const response = await fetch('/api/approvals')

      if (!response.ok) {
        throw new Error('Could not load approvals')
      }

      return response.json() as Promise<{ items: Approval[] }>
    },
  })

  const decision = useMutation({
    mutationFn: async ({
      actionId,
      value,
    }: {
      actionId: string
      value: Decision
    }) => {
      const response = await fetch(
        `/api/approvals/${encodeURIComponent(actionId)}/decision`,
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
          },
          body: JSON.stringify({
            decision: value,
          }),
        },
      )

      if (!response.ok) {
        let message = 'Decision could not be recorded.'

        try {
          const body = await response.json()
          message = body.detail || body.error || message
        } catch {
          // use fallback
        }

        throw new Error(message)
      }

      return response.json()
    },

    onSuccess: async () => {
      await queryClient.invalidateQueries({
        queryKey: ['approvals'],
      })
    },
  })

  function decide(
    actionId: string,
    value: Decision,
  ) {
    const label =
      value === 'approved'
        ? 'approve'
        : 'reject'

    const confirmed = window.confirm(
      `Are you sure you want to ${label} this action?`,
    )

    if (!confirmed) return

    decision.mutate({
      actionId,
      value,
    })
  }

  return (
    <div className="page">
      <header className="simple-page-header">
        <div>
          <span className="eyebrow">Human control plane</span>
          <h1>Approvals</h1>
          <p>
            Review consequential actions before execution.
          </p>
        </div>
      </header>

      {decision.isError && (
        <div className="table-state error">
          {decision.error instanceof Error
            ? decision.error.message
            : 'Decision failed.'}
        </div>
      )}

      <section className="approval-list">
        {query.isLoading && (
          <div className="table-state">
            Loading approvals…
          </div>
        )}

        {query.isError && (
          <div className="table-state error">
            Could not load approvals.
          </div>
        )}

        {query.data?.items.length === 0 && (
          <div className="table-state">
            No actions awaiting review.
          </div>
        )}

        {query.data?.items.map((item, index) => {
          const actionId =
            item.action_id ||
            item.id

          const isPending =
            item.status === 'pending_human'

          const isWorking =
            decision.isPending &&
            decision.variables?.actionId === actionId

          return (
            <article
              className="approval-card"
              key={actionId || index}
            >
              <div className="approval-icon">
                {item.status === 'human_approved'
                  ? <CheckCircle2 size={17} />
                  : isPending
                    ? <Clock3 size={17} />
                    : <ShieldCheck size={17} />}
              </div>

              <div className="approval-main">
                <div className="approval-top">
                  <strong>
                    {human(item.action_type || 'Action')}
                  </strong>

                  <span
                    className={`approval-status status-${item.status}`}
                  >
                    {human(item.status || 'unknown')}
                  </span>
                </div>

                <p>
                  {item.rationale ||
                    'No rationale supplied.'}
                </p>

                <div className="approval-meta">
                  Requested by{' '}
                  {human(
                    item.requested_by ||
                    'system',
                  )}
                </div>

                {item.human_decision && (
                  <div className="approval-decision">
                    Decision: {human(item.human_decision)}
                    {item.human_decided_by
                      ? ` · ${item.human_decided_by}`
                      : ''}
                  </div>
                )}

                {isPending &&
                  canDecide &&
                  actionId && (
                    <div className="approval-actions">
                      <button
                        className="decision-button approve"
                        disabled={isWorking}
                        onClick={() =>
                          decide(actionId, 'approved')
                        }
                      >
                        <Check size={16} />
                        Approve
                      </button>

                      <button
                        className="decision-button reject"
                        disabled={isWorking}
                        onClick={() =>
                          decide(actionId, 'rejected')
                        }
                      >
                        <X size={16} />
                        Reject
                      </button>
                    </div>
                  )}

                {isPending && !canDecide && (
                  <div className="approval-permission">
                    Manager or administrator approval required.
                  </div>
                )}
              </div>
            </article>
          )
        })}
      </section>
    </div>
  )
}

function human(value: string) {
  return value
    .replaceAll('_', ' ')
    .replace(/\b\w/g, (x) => x.toUpperCase())
}
