import { useQuery } from '@tanstack/react-query'

type Profile = Record<string, unknown>

export default function ScoringPage() {
  const query = useQuery({
    queryKey: ['scoring-profiles'],
    queryFn: async () => {
      const response = await fetch('/api/scoring-profiles')
      if (!response.ok) throw new Error('Could not load scoring profiles')

      return response.json() as Promise<{ items: Profile[] }>
    },
  })

  return (
    <div className="page">
      <header className="simple-page-header">
        <span className="eyebrow">Decision model</span>
        <h1>Scoring</h1>
        <p>Read-only view of the active commercial scoring configuration.</p>
      </header>

      <div className="profile-grid">
        {query.isLoading && <div className="table-state">Loading profiles…</div>}

        {query.data?.items.map((profile, index) => (
          <article className="profile-card" key={index}>
            <span className="eyebrow">Active profile</span>
            <h2>{profileName(profile)}</h2>

            <div className="profile-fields">
              {Object.entries(profile)
                .filter(([, value]) => value !== null)
                .slice(0, 10)
                .map(([key, value]) => (
                  <div key={key}>
                    <span>{human(key)}</span>
                    <strong>{display(value)}</strong>
                  </div>
                ))}
            </div>
          </article>
        ))}
      </div>
    </div>
  )
}

function profileName(profile: Profile) {
  return String(
    profile.name ||
    profile.profile_name ||
    profile.version ||
    profile.profile_version ||
    profile.score_type ||
    'Scoring profile'
  )
}

function display(value: unknown) {
  if (typeof value === 'object') return JSON.stringify(value)
  return String(value)
}

function human(value: string) {
  return value
    .replaceAll('_', ' ')
    .replace(/\b\w/g, (x) => x.toUpperCase())
}
