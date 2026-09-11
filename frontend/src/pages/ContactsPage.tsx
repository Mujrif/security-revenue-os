import { useQuery } from '@tanstack/react-query'
import { Mail, Phone, UserRound } from 'lucide-react'

type Contact = Record<string, unknown>

export default function ContactsPage() {
  const query = useQuery({
    queryKey: ['contacts'],
    queryFn: async () => {
      const response = await fetch('/api/contacts')
      if (!response.ok) throw new Error('Could not load contacts')

      return response.json() as Promise<{
        total: number
        items: Contact[]
      }>
    },
  })

  return (
    <div className="page">
      <header className="opportunities-header">
        <div>
          <span className="eyebrow">Relationship intelligence</span>
          <h1>Contacts</h1>
          <p>Decision makers, procurement contacts and commercial relationships.</p>
        </div>

        <div className="opportunity-count">
          {query.data?.total ?? '—'} contacts
        </div>
      </header>

      {query.isLoading ? (
        <div className="table-state">Loading contacts…</div>
      ) : query.data?.items.length === 0 ? (
        <div className="clean-empty-state">
          <div className="empty-icon"><UserRound size={18} /></div>
          <h2>No contacts captured yet</h2>
          <p>
            Contacts discovered through buyer intelligence and enrichment will
            appear here automatically.
          </p>
        </div>
      ) : (
        <div className="contact-grid">
          {query.data?.items.map((contact, index) => (
            <ContactCard key={String(contact.id || index)} contact={contact} />
          ))}
        </div>
      )}
    </div>
  )
}

function ContactCard({ contact }: { contact: Contact }) {
  const name =
    string(contact.full_name) ||
    string(contact.name) ||
    [string(contact.first_name), string(contact.last_name)]
      .filter(Boolean)
      .join(' ') ||
    'Unnamed contact'

  const role =
    string(contact.job_title) ||
    string(contact.title) ||
    string(contact.role) ||
    'Role not confirmed'

  const email = string(contact.email)
  const phone = string(contact.phone)

  return (
    <article className="contact-card">
      <div className="contact-avatar">
        {name.charAt(0).toUpperCase()}
      </div>

      <div>
        <strong>{name}</strong>
        <span>{role}</span>

        {email && (
          <small>
            <Mail size={11} />
            {email}
          </small>
        )}

        {phone && (
          <small>
            <Phone size={11} />
            {phone}
          </small>
        )}
      </div>
    </article>
  )
}

function string(value: unknown) {
  return typeof value === 'string' && value.trim() ? value : ''
}
