const stages = [
  {
    name: 'Review',
    items: [
      ['Security & Fire Maintenance', 'NHS Wales', 'Relevance 90'],
      ['Remote CCTV – All Fleet', 'WM Trains', '£1.75m · Review'],
    ],
  },
  {
    name: 'Pursuit',
    items: [
      ['Mobile Patrol Services', 'Local Authority', '£810k'],
      ['Rail Security Staffing', 'Transport Operator', '£540k'],
    ],
  },
  {
    name: 'Bid',
    items: [
      ['Estate Guarding Contract', 'Housing Association', '£540k'],
    ],
  },
  {
    name: 'Submitted',
    items: [
      ['Event Security Services', 'Venue Group', '£225k'],
    ],
  },
]

export default function PipelinePage() {
  return (
    <div className="page">
      <header className="simple-page-header">
        <div>
          <span className="eyebrow">Commercial workflow</span>
          <h1>Pipeline</h1>
          <p>Qualified opportunities moving through commercial execution.</p>
        </div>
      </header>

      <div className="pipeline-board">
        {stages.map((stage) => (
          <section className="pipeline-column" key={stage.name}>
            <header>
              <strong>{stage.name}</strong>
              <span>{stage.items.length}</span>
            </header>

            <div className="pipeline-items">
              {stage.items.map(([title, buyer, meta]) => (
                <article className="pipeline-card" key={title}>
                  <strong>{title}</strong>
                  <span>{buyer}</span>
                  <small>{meta}</small>
                </article>
              ))}
            </div>
          </section>
        ))}
      </div>

      <p className="data-note">
        Pipeline commercial records are currently illustrative until GHL sync
        is enabled.
      </p>
    </div>
  )
}
