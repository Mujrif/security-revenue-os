import { useEffect, useState } from 'react'
import { NavLink, Outlet, useLocation } from 'react-router-dom'
import { chatHistoryChangeEvent, readChatHistory } from '../features/chat/chatStorage'
import type { ChatHistoryItem } from '../features/chat/chatStorage'
import { useAuth } from '../features/auth/AuthContext'
import {
  BarChart3,
  Building2,
  CheckSquare,
  FileText,
  LayoutDashboard,
  LogOut,
  Menu,
  MessageSquare,
  Network,
  Plus,
  Search,
  Settings2,
  Users,
  X,
} from 'lucide-react'

const primaryNav = [
  { label: 'Chat', path: '/chat', icon: MessageSquare },
  { label: 'Dashboard', path: '/dashboard', icon: LayoutDashboard },
  { label: 'Opportunities', path: '/opportunities', icon: Search },
  { label: 'Tenders', path: '/tenders', icon: FileText },
  { label: 'Pipeline', path: '/pipeline', icon: Network },
  { label: 'Companies', path: '/companies', icon: Building2 },
  { label: 'Contacts', path: '/contacts', icon: Users },
  { label: 'Approvals', path: '/approvals', icon: CheckSquare },
  { label: 'Reports', path: '/reports', icon: BarChart3 },
  { label: 'Scoring', path: '/settings/scoring', icon: Settings2 },
]

function workspaceHeader(path: string) {
  if (path.startsWith('/chat'))
    return { title: 'Commander', subtitle: 'AI Commercial Team', live: true }

  if (path.startsWith('/opportunities/'))
    return { title: 'Opportunity', subtitle: 'Commercial Intelligence', live: false }

  const routes: Record<string, [string, string]> = {
    '/dashboard': ['Dashboard', 'Commercial Overview'],
    '/opportunities': ['Opportunities', 'Market Intelligence'],
    '/tenders': ['Tenders', 'Procurement Intelligence'],
    '/pipeline': ['Pipeline', 'Commercial Workflow'],
    '/companies': ['Companies', 'Buyer Intelligence'],
    '/contacts': ['Contacts', 'Relationship Intelligence'],
    '/approvals': ['Approvals', 'Human Control Plane'],
    '/reports': ['Reports', 'Management Intelligence'],
    '/settings/scoring': ['Scoring', 'Decision Model'],
  }

  const match = routes[path] || ['STM Revenue OS', 'Commercial Intelligence']

  return { title: match[0], subtitle: match[1], live: false }
}

export default function AppLayout() {
  const [sidebarOpen, setSidebarOpen] = useState(false)
  const location = useLocation()
  const header = workspaceHeader(location.pathname)
  const [history, setHistory] = useState<ChatHistoryItem[]>([])
  const { user, logout } = useAuth()

  useEffect(() => {
    const refreshHistory = () => {
      setHistory(readChatHistory())
    }

    refreshHistory()

    window.addEventListener(
      chatHistoryChangeEvent(),
      refreshHistory,
    )

    window.addEventListener('storage', refreshHistory)

    return () => {
      window.removeEventListener(
        chatHistoryChangeEvent(),
        refreshHistory,
      )

      window.removeEventListener('storage', refreshHistory)
    }
  }, [])

  return (
    <div className="app-shell">
      <aside className={`sidebar ${sidebarOpen ? 'sidebar-open' : ''}`}>
        <div className="sidebar-header">
          <div className="brand">
            <div className="brand-mark">S</div>

            <div className="brand-copy">
              <strong>STM Revenue OS</strong>
              <span>Commercial Intelligence</span>
            </div>
          </div>

          <button
            className="icon-button mobile-only"
            onClick={() => setSidebarOpen(false)}
            aria-label="Close navigation"
          >
            <X size={18} />
          </button>
        </div>

        <NavLink
          to="/chat"
          className="new-chat-button"
          onClick={() => setSidebarOpen(false)}
        >
          <Plus size={17} />
          <span>New chat</span>
        </NavLink>

        <nav className="sidebar-nav">
          <div className="nav-label">Workspace</div>

          {primaryNav.map(({ label, path, icon: Icon }) => (
            <NavLink
              key={path}
              to={path}
              onClick={() => setSidebarOpen(false)}
              className={({ isActive }) =>
                `nav-item ${isActive ? 'active' : ''}`
              }
            >
              <Icon size={17} strokeWidth={1.8} />
              <span>{label}</span>
            </NavLink>
          ))}
        </nav>

        <div className="sidebar-history">
          <div className="nav-label">Recent</div>

          {history.length === 0 ? (
            <div className="history-empty">No conversations yet</div>
          ) : (
            history.map((conversation) => (
              <NavLink
                key={conversation.id}
                to={`/chat?session=${encodeURIComponent(conversation.id)}`}
                className="history-item"
                onClick={() => setSidebarOpen(false)}
                title={conversation.title}
              >
                {conversation.title}
              </NavLink>
            ))
          )}
        </div>

        <div className="sidebar-footer">
          <div className="account-avatar">
            {(user?.full_name || user?.email || 'S').charAt(0).toUpperCase()}
          </div>

          <div className="account-copy">
            <strong>{user?.full_name || user?.email}</strong>
            <span>
              {user?.role
                ? user.role.charAt(0).toUpperCase() + user.role.slice(1)
                : 'User'}
            </span>
          </div>

          <button
            className="logout-button"
            onClick={() => void logout()}
            title="Sign out"
            aria-label="Sign out"
          >
            <LogOut size={16} />
          </button>
        </div>
      </aside>

      {sidebarOpen && (
        <button
          className="sidebar-overlay"
          onClick={() => setSidebarOpen(false)}
          aria-label="Close navigation"
        />
      )}

      <main className="workspace">
        <header className="workspace-header">
          <button
            className="icon-button mobile-only"
            onClick={() => setSidebarOpen(true)}
            aria-label="Open navigation"
          >
            <Menu size={19} />
          </button>

          <div className="workspace-product">
            <strong>{header.title}</strong>
            <span>
              {header.live && <i />}
              {header.subtitle}
            </span>
          </div>
        </header>

        <div className="workspace-content">
          <Outlet />
        </div>
      </main>
    </div>
  )
}
