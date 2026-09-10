type Props = {
  title: string
}

export default function PlaceholderPage({ title }: Props) {
  return (
    <div className="page">
      <div className="page-heading">
        <div>
          <h1>{title}</h1>
          <p>This workspace will be connected to Security Revenue OS.</p>
        </div>
      </div>

      <div className="empty-state">
        <span>{title}</span>
        <p>Ready for the next build stage.</p>
      </div>
    </div>
  )
}
