import { Building2, Mail, ShieldCheck } from 'lucide-react'

export default function CompaniesPage() {
  return (
    <div className="page">
      <header className="simple-page-header">
        <div>
          <span className="eyebrow">Buyer intelligence</span>
          <h1>Companies</h1>
          <p>Buyer relationships, procurement activity and commercial context.</p>
        </div>
      </header>

      <section className="buyer-card">
        <div className="buyer-heading">
          <div className="buyer-icon">
            <Building2 size={18} />
          </div>

          <div>
            <span className="eyebrow">Buyer 360</span>
            <h2>NHS Wales Shared Services Partnership</h2>
            <p>Healthcare · Public sector</p>
          </div>

          <span className="live-badge">Live buyer</span>
        </div>

        <div className="buyer-stats">
          <div><span>Live opportunities</span><strong>1</strong></div>
          <div><span>Known contacts</span><strong>3*</strong></div>
          <div><span>Current relevance</span><strong>90</strong></div>
          <div><span>Eligibility</span><strong>Unknown</strong></div>
        </div>
      </section>

      <div className="buyer-grid">
        <section className="detail-card">
          <header>
            <span className="eyebrow">Recommended action</span>
            <h2>Next best moves</h2>
          </header>

          <div className="buyer-action">
            <Mail size={16} />
            <div>
              <strong>Resolve procurement contact path</strong>
              <span>
                Use source contact and buyer intelligence before promotion.
              </span>
            </div>
          </div>

          <div className="buyer-action">
            <ShieldCheck size={16} />
            <div>
              <strong>Confirm mandatory eligibility</strong>
              <span>
                Validate tender-specific accreditation and capability evidence.
              </span>
            </div>
          </div>
        </section>

        <section className="detail-card">
          <header>
            <span className="eyebrow">Commercial intelligence</span>
            <h2>Buyer profile</h2>
          </header>

          <div className="detail-row">
            <span>Spend & awards</span>
            <strong>Research required</strong>
          </div>
          <div className="detail-row">
            <span>Routes to market</span>
            <strong>Framework analysis pending</strong>
          </div>
          <div className="detail-row">
            <span>Decision makers</span>
            <strong>3 seeded*</strong>
          </div>
          <div className="detail-row">
            <span>Relationship state</span>
            <strong>Unverified</strong>
          </div>
        </section>
      </div>

      <p className="data-note">* Seeded/demo relationship data.</p>
    </div>
  )
}
