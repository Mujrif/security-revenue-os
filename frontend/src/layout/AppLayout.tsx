import { useEffect, useState } from 'react'
import { NavLink, Outlet } from 'react-router-dom'
import { chatHistoryChangeEvent, readChatHistory } from '../features/chat/chatStorage'
import type { ChatHistoryItem } from '../features/chat/chatStorage'
import {
  BarChart3,
  Building2,
  CheckSquare,
  FileText,
  LayoutDashboard,
  Menu,
  MessageSquare,
  Network,
  Plus,
  Search,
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
]

export default function AppLayout() {
  const [sidebarOpen, setSidebarOpen] = useState(false)
  const [history, setHistory] = useState<ChatHistoryItem[]>([])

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
          <div className="account-avatar">S</div>

          <div className="account-copy">
            <strong>STM Security</strong>
            <span>Revenue Operations</span>
          </div>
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
            <strong>Commander</strong>
            <span>
              <i />
              AI Commercial Team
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
